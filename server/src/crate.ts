import crypto from "node:crypto";
import type { PoolClient } from "pg";
import { pool, query } from "./db.js";
import { localDayKey, normalizeTimeZone } from "./day.js";
import { buildCrate, dailyCount, type RankArtist, type RankTrack } from "./ranking.js";

export type CrateDecision = {
  trackID: string;
  action: "dig" | "skip";
  listenSeconds: number;
};

export type CratePayload = {
  crateId: string;
  dateKey: string;
  trackIDs: string[];
  currentIndex: number;
  recapSeen: boolean;
  opened: boolean;
  decisions: CrateDecision[];
};

type CrateRow = {
  id: string;
  day: string;
  track_ids: string[];
  current_index: number;
  recap_seen: boolean;
  opened: boolean;
  timezone: string;
};

export class CrateError extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

async function withTransaction<T>(fn: (client: PoolClient) => Promise<T>): Promise<T> {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const result = await fn(client);
    await client.query("COMMIT");
    return result;
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}

async function loadDecisions(client: PoolClient, crateId: string): Promise<CrateDecision[]> {
  const rows = await client.query<{ track_id: string; action: "dig" | "skip"; listen_seconds: number }>(
    `SELECT track_id, action, listen_seconds
     FROM crate_events
     WHERE crate_id = $1 AND undone = false
     ORDER BY created_at ASC`,
    [crateId],
  );
  return rows.rows.map((row) => ({
    trackID: row.track_id,
    action: row.action,
    listenSeconds: row.listen_seconds,
  }));
}

function payload(row: CrateRow, decisions: CrateDecision[]): CratePayload {
  return {
    crateId: row.id,
    dateKey: row.day,
    trackIDs: row.track_ids,
    currentIndex: row.current_index,
    recapSeen: row.recap_seen,
    opened: row.opened,
    decisions,
  };
}

async function readCrate(client: PoolClient, userId: string, day: string, lock: boolean): Promise<CrateRow | null> {
  const result = await client.query<CrateRow>(
    `SELECT id, day::text, track_ids, current_index, recap_seen, opened, timezone
     FROM daily_crates
     WHERE user_id = $1 AND day = $2
     ${lock ? "FOR UPDATE" : ""}`,
    [userId, day],
  );
  return result.rows[0] ?? null;
}

async function generateTrackIDs(client: PoolClient, userId: string, day: string): Promise<string[]> {
  const profile = await client.query<{
    favorite_genres: string[];
    favorite_artist_ids: string[];
    personalization: boolean;
  }>("SELECT favorite_genres, favorite_artist_ids, personalization FROM profiles WHERE user_id = $1", [userId]);
  const artists = await client.query<{ id: string; weekly_listeners: number }>("SELECT id, weekly_listeners FROM artists");
  const tracks = await client.query<{
    id: string;
    artist_id: string;
    primary_genre: string;
    secondary_genre: string | null;
    descriptors: string[];
    status: string;
  }>("SELECT id, artist_id, primary_genre, secondary_genre, descriptors, status FROM tracks");
  const saved = await client.query<{ track_id: string }>("SELECT track_id FROM saved_records WHERE user_id = $1", [userId]);
  const follows = await client.query<{ artist_id: string }>("SELECT artist_id FROM follows WHERE user_id = $1", [userId]);
  const blocks = await client.query<{ artist_id: string }>("SELECT artist_id FROM blocks WHERE user_id = $1", [userId]);
  const skips = await client.query<{ genre: string; count: number }>("SELECT genre, count FROM skip_counts WHERE user_id = $1", [userId]);
  const heard = await client.query<{ track_id: string; heard_at: Date }>("SELECT track_id, heard_at FROM heard_tracks WHERE user_id = $1", [userId]);
  const rankArtists: RankArtist[] = artists.rows.map((row) => ({ id: row.id, weeklyListeners: row.weekly_listeners }));
  const rankTracks: RankTrack[] = tracks.rows.map((row) => ({
    id: row.id,
    artistId: row.artist_id,
    primaryGenre: row.primary_genre,
    secondaryGenre: row.secondary_genre,
    descriptors: row.descriptors,
    status: row.status,
  }));
  const available = rankTracks.filter((track) => track.status === "approved");
  const count = dailyCount(new Set(available.map((track) => track.artistId)).size);
  const picks = buildCrate({
    artists: rankArtists,
    tracks: rankTracks,
    favoriteGenres: profile.rows[0]?.favorite_genres ?? [],
    favoriteArtistIDs: profile.rows[0]?.favorite_artist_ids ?? [],
    savedTrackIDs: saved.rows.map((row) => row.track_id),
    follows: new Set(follows.rows.map((row) => row.artist_id)),
    blocked: new Set(blocks.rows.map((row) => row.artist_id)),
    skipCounts: Object.fromEntries(skips.rows.map((row) => [row.genre, row.count])),
    heard: Object.fromEntries(heard.rows.map((row) => [row.track_id, row.heard_at])),
    personalization: profile.rows[0]?.personalization ?? true,
    excludedTrackIDs: new Set(),
    excludedArtistIDs: new Set(),
    count,
    now: new Date(),
    dayKey: day,
  });
  return picks.map((track) => track.id);
}

export async function rememberTimeZone(userId: string, timeZone: string) {
  await query("UPDATE profiles SET timezone = $2 WHERE user_id = $1", [userId, normalizeTimeZone(timeZone)]);
}

export async function ensureCrate(userId: string, timeZone: string, now = new Date()): Promise<CratePayload> {
  const zone = normalizeTimeZone(timeZone);
  const day = localDayKey(zone, now);
  return withTransaction(async (client) => {
    let row = await readCrate(client, userId, day, true);
    if (!row) {
      const ids = await generateTrackIDs(client, userId, day);
      await client.query(
        `INSERT INTO daily_crates (id, user_id, day, track_ids, timezone)
         VALUES ($1, $2, $3, $4, $5)
         ON CONFLICT (user_id, day) DO NOTHING`,
        [crypto.randomUUID(), userId, day, ids, zone],
      );
      await client.query(
        `INSERT INTO crate_history (user_id, day, track_ids)
         VALUES ($1, $2, $3)
         ON CONFLICT (user_id, day) DO NOTHING`,
        [userId, day, ids],
      );
      row = await readCrate(client, userId, day, true);
    }
    if (!row) throw new CrateError(500, "Could not lock today's crate");
    return payload(row, await loadDecisions(client, row.id));
  });
}

export async function openCrate(userId: string, timeZone: string): Promise<CratePayload> {
  const crate = await ensureCrate(userId, timeZone);
  await query("UPDATE daily_crates SET opened = true WHERE id = $1", [crate.crateId]);
  return { ...crate, opened: true };
}

export async function recordAction(
  userId: string,
  timeZone: string,
  trackId: string,
  action: "dig" | "skip",
  listenSeconds: number,
): Promise<CratePayload> {
  const zone = normalizeTimeZone(timeZone);
  const day = localDayKey(zone);
  return withTransaction(async (client) => {
    await ensureCrateLocked(client, userId, day, zone);
    const row = await readCrate(client, userId, day, true);
    if (!row) throw new CrateError(500, "Could not lock today's crate");

    const existing = await client.query<{ id: string }>(
      "SELECT id FROM crate_events WHERE crate_id = $1 AND track_id = $2 AND undone = false",
      [row.id, trackId],
    );
    if (existing.rows[0]) {
      return payload(row, await loadDecisions(client, row.id));
    }

    if (!row.track_ids.includes(trackId)) {
      throw new CrateError(409, "That track is not in today's crate");
    }
    if (row.current_index >= row.track_ids.length) {
      throw new CrateError(409, "Today's crate is already finished");
    }
    const expected = row.track_ids[row.current_index];
    if (expected !== trackId) {
      throw new CrateError(409, "That track is not the current crate pick");
    }

    try {
      await client.query(
        `INSERT INTO crate_events (id, user_id, track_id, day, action, listen_seconds, crate_id)
         VALUES ($1, $2, $3, $4, $5, $6, $7)`,
        [crypto.randomUUID(), userId, trackId, day, action, listenSeconds, row.id],
      );
    } catch (error) {
      const code = (error as { code?: string }).code;
      if (code === "23505") {
        const current = await readCrate(client, userId, day, false);
        if (!current) throw error;
        return payload(current, await loadDecisions(client, current.id));
      }
      throw error;
    }
    await client.query(
      `INSERT INTO heard_tracks (user_id, track_id, heard_at) VALUES ($1, $2, now())
       ON CONFLICT (user_id, track_id) DO UPDATE SET heard_at = now()`,
      [userId, trackId],
    );
    await client.query("INSERT INTO dig_days (user_id, day) VALUES ($1, $2) ON CONFLICT DO NOTHING", [userId, day]);
    if (action === "dig") {
      await client.query(
        "INSERT INTO saved_records (user_id, track_id) VALUES ($1, $2) ON CONFLICT DO NOTHING",
        [userId, trackId],
      );
    } else {
      const track = await client.query<{ primary_genre: string }>("SELECT primary_genre FROM tracks WHERE id = $1", [trackId]);
      if (track.rows[0]) {
        await client.query(
          `INSERT INTO skip_counts (user_id, genre, count) VALUES ($1, $2, 1)
           ON CONFLICT (user_id, genre) DO UPDATE SET count = skip_counts.count + 1`,
          [userId, track.rows[0].primary_genre],
        );
      }
    }
    const next = row.current_index + 1;
    const recap = next >= row.track_ids.length;
    await client.query(
      "UPDATE daily_crates SET current_index = $2, recap_seen = $3, opened = true WHERE id = $1",
      [row.id, next, recap],
    );
    const updated = await readCrate(client, userId, day, false);
    if (!updated) throw new CrateError(500, "Could not reload today's crate");
    return payload(updated, await loadDecisions(client, updated.id));
  });
}

export async function undoAction(userId: string, timeZone: string): Promise<CratePayload> {
  const zone = normalizeTimeZone(timeZone);
  const day = localDayKey(zone);
  return withTransaction(async (client) => {
    await ensureCrateLocked(client, userId, day, zone);
    const row = await readCrate(client, userId, day, true);
    if (!row) throw new CrateError(500, "Could not lock today's crate");
    const last = await client.query<{ id: string; track_id: string; action: string }>(
      `SELECT id, track_id, action FROM crate_events
       WHERE crate_id = $1 AND undone = false
       ORDER BY created_at DESC LIMIT 1`,
      [row.id],
    );
    const event = last.rows[0];
    if (!event) {
      return payload(row, await loadDecisions(client, row.id));
    }
    await client.query("UPDATE crate_events SET undone = true WHERE id = $1", [event.id]);
    const index = Math.max(0, row.current_index - 1);
    await client.query(
      "UPDATE daily_crates SET current_index = $2, recap_seen = false WHERE id = $1",
      [row.id, index],
    );
    if (event.action === "dig") {
      await client.query("DELETE FROM saved_records WHERE user_id = $1 AND track_id = $2", [userId, event.track_id]);
    }
    await client.query("DELETE FROM heard_tracks WHERE user_id = $1 AND track_id = $2", [userId, event.track_id]);
    const updated = await readCrate(client, userId, day, false);
    if (!updated) throw new CrateError(500, "Could not reload today's crate");
    return payload(updated, await loadDecisions(client, updated.id));
  });
}

async function ensureCrateLocked(client: PoolClient, userId: string, day: string, zone: string) {
  const existing = await readCrate(client, userId, day, true);
  if (existing) return;
  const ids = await generateTrackIDs(client, userId, day);
  await client.query(
    `INSERT INTO daily_crates (id, user_id, day, track_ids, timezone)
     VALUES ($1, $2, $3, $4, $5)
     ON CONFLICT (user_id, day) DO NOTHING`,
    [crypto.randomUUID(), userId, day, ids, zone],
  );
  await client.query(
    `INSERT INTO crate_history (user_id, day, track_ids)
     VALUES ($1, $2, $3)
     ON CONFLICT (user_id, day) DO NOTHING`,
    [userId, day, ids],
  );
}

/**
 * Rebuild today's crate only when it has not been opened or acted on yet.
 * This lets a newly seeded demo catalog reach people with a pre-created crate
 * without changing picks they've already started listening to.
 */
export async function refreshUnopenedTodayCrates(): Promise<number> {
  const candidates = await query<{ user_id: string; day: string; timezone: string }>(
    `SELECT c.user_id, c.day::text, c.timezone
     FROM daily_crates c
     WHERE c.current_index = 0
       AND c.opened = false
       AND c.day = (now() AT TIME ZONE c.timezone)::date
       AND NOT EXISTS (SELECT 1 FROM crate_events e WHERE e.crate_id = c.id)
     ORDER BY c.user_id`,
  );
  let refreshed = 0;
  for (const candidate of candidates.rows) {
    const updated = await withTransaction(async (client) => {
      const row = await readCrate(client, candidate.user_id, candidate.day, true);
      if (!row || row.opened || row.current_index !== 0) return false;
      const events = await client.query<{ id: string }>(
        "SELECT id FROM crate_events WHERE crate_id = $1 LIMIT 1",
        [row.id],
      );
      if (events.rows.length) return false;

      const trackIDs = await generateTrackIDs(client, candidate.user_id, candidate.day);
      await client.query("UPDATE daily_crates SET track_ids = $2 WHERE id = $1", [row.id, trackIDs]);
      await client.query(
        "UPDATE crate_history SET track_ids = $3 WHERE user_id = $1 AND day = $2",
        [candidate.user_id, candidate.day, trackIDs],
      );
      return true;
    });
    if (updated) refreshed += 1;
  }
  return refreshed;
}

export async function crateHistory(userId: string) {
  const rows = await query<{ day: string; track_ids: string[] }>(
    "SELECT day::text, track_ids FROM crate_history WHERE user_id = $1 ORDER BY day DESC",
    [userId],
  );
  return rows.rows.map((row) => ({ dateKey: row.day, trackIDs: row.track_ids }));
}

export async function diggingStreak(userId: string, timeZone: string, now = new Date()): Promise<number> {
  const zone = normalizeTimeZone(timeZone);
  const rows = await query<{ day: string }>("SELECT day::text FROM dig_days WHERE user_id = $1", [userId]);
  const days = new Set(rows.rows.map((row) => row.day));
  let streak = 0;
  let cursor = localDayKey(zone, now);
  if (!days.has(cursor)) {
    const yesterday = new Date(now.getTime() - 24 * 60 * 60 * 1000);
    cursor = localDayKey(zone, yesterday);
  }
  while (days.has(cursor)) {
    streak += 1;
    const previous = new Date(`${cursor}T12:00:00Z`);
    previous.setUTCDate(previous.getUTCDate() - 1);
    cursor = previous.toISOString().slice(0, 10);
  }
  return streak;
}
