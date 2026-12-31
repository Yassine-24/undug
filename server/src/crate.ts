import crypto from "node:crypto";
import type { PoolClient } from "pg";
import { pool, query } from "./db.js";
import { localDayKey, normalizeTimeZone } from "./day.js";
import { bumpTasteRevision, currentRevision, drawDailyPicks, drawExtraPicks, persistDrawnContext } from "./picks.js";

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
  tasteRevision?: number;
  currentRevision?: number;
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

function payload(row: CrateRow, decisions: CrateDecision[], revisions?: { tasteRevision?: number; currentRevision?: number }): CratePayload {
  return {
    crateId: row.id,
    dateKey: row.day,
    trackIDs: row.track_ids,
    currentIndex: row.current_index,
    recapSeen: row.recap_seen,
    opened: row.opened,
    decisions,
    tasteRevision: revisions?.tasteRevision,
    currentRevision: revisions?.currentRevision,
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

async function generateTrackIDs(client: PoolClient, userId: string, day: string, crateId: string): Promise<string[]> {
  const drawn = await drawDailyPicks(client, userId, day, crateId, new Date());
  return drawn.ids;
}

export async function rememberTimeZone(userId: string, timeZone: string) {
  await query("UPDATE profiles SET timezone = $2 WHERE user_id = $1", [userId, normalizeTimeZone(timeZone)]);
}

export async function ensureCrate(userId: string, timeZone: string, now = new Date()): Promise<CratePayload> {
  const zone = normalizeTimeZone(timeZone);
  const day = localDayKey(zone, now);
  return withTransaction(async (client) => {
    await client.query("SELECT 1 FROM profiles WHERE user_id=$1 FOR UPDATE",[userId]);
    let row = await readCrate(client, userId, day, true);
    if (row && !row.opened && !row.track_ids.length) {
      await client.query("DELETE FROM daily_crates WHERE id=$1",[row.id]);
      await client.query("DELETE FROM crate_history WHERE user_id=$1 AND day=$2",[userId,day]);
      row = null;
    }
    if (!row) {
      const crateId = crypto.randomUUID();
      const drawn = await drawDailyPicks(client, userId, day, crateId, now);
      await client.query(
        `INSERT INTO daily_crates (id, user_id, day, track_ids, timezone, ranking_version, taste_revision, draw_seed)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
         ON CONFLICT (user_id, day) DO NOTHING`,
        [crateId, userId, day, drawn.ids, zone, drawn.rankingVersion, drawn.tasteRevision, drawn.seed],
      );
      await persistDrawnContext(client, userId, { crateId }, drawn.picks, drawn.catalog);
      await client.query(
        `INSERT INTO crate_history (user_id, day, track_ids)
         VALUES ($1, $2, $3)
         ON CONFLICT (user_id, day) DO NOTHING`,
        [userId, day, drawn.ids],
      );
      row = await readCrate(client, userId, day, true);
    }
    if (!row) throw new CrateError(500, "Could not lock today's crate");
    const revision = await currentRevision(client, userId);
    return payload(row, await loadDecisions(client, row.id), { tasteRevision: revision, currentRevision: revision });
  });
}

export async function openCrate(userId: string, timeZone: string): Promise<CratePayload> {
  const crate = await ensureCrate(userId, timeZone);
  await query("UPDATE daily_crates SET opened = true WHERE id = $1", [crate.crateId]);
  return { ...crate, opened: true };
}

export type DecisionOptions = {
  requestId?: string;
  batchId?: string;
  expectedIndex?: number;
  unavailable?: boolean;
  decisionId?: string;
};

export async function recordAction(
  userId: string,
  timeZone: string,
  trackId: string,
  action: "dig" | "skip",
  listenSeconds: number,
  options: DecisionOptions = {},
): Promise<CratePayload | ExtraBatchPayload> {
  const zone = normalizeTimeZone(timeZone);
  const day = localDayKey(zone);
  return withTransaction(async (client) => {
    await client.query("SELECT 1 FROM profiles WHERE user_id = $1 FOR UPDATE", [userId]);
    if (options.requestId) {
      const receipt = await readReceipt(client, userId, options.requestId);
      if (receipt) {
        if (receipt.payload_fingerprint !== fingerprint(action, trackId, listenSeconds, options)) {
          throw new CrateError(409, "That request ID was already used with a different payload");
        }
        return latestBatchState(client, userId, day, options.batchId);
      }
    }
    if (options.batchId) {
      const daily = await readCrate(client, userId, day, false);
      if (!daily || daily.id !== options.batchId) {
        return recordExtraAction(client, userId, day, trackId, action, listenSeconds, options);
      }
    }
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
    if (options.expectedIndex != null && options.expectedIndex !== row.current_index) {
      throw new CrateError(409, "That crate position is stale");
    }

    const context = await client.query<{ id: string; playable_seconds: number | null }>(
      "SELECT id, playable_seconds FROM pick_context WHERE crate_id = $1 AND track_id = $2",
      [row.id, trackId],
    );
    const playable = context.rows[0]?.playable_seconds;
    const clamped = playable && Number.isFinite(playable) ? Math.min(listenSeconds, playable) : listenSeconds;
    const ignored = Boolean(options.unavailable);

    try {
      await client.query(
        `INSERT INTO crate_events (id, user_id, track_id, day, action, listen_seconds, crate_id, request_id, ignored_for_learning)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
        [crypto.randomUUID(), userId, trackId, day, action, clamped, row.id, options.requestId ?? null, ignored],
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
    if (context.rows[0]) {
      await client.query(
        "UPDATE crate_events SET pick_context_id = $2, playable_seconds = $3 WHERE crate_id = $1 AND track_id = $4 AND undone = false",
        [row.id, context.rows[0].id, context.rows[0].playable_seconds, trackId],
      );
    }
    if (!ignored) await bumpTasteRevision(client, userId);
    await client.query(
      `INSERT INTO heard_tracks (user_id, track_id, heard_at) VALUES ($1, $2, now())
       ON CONFLICT (user_id, track_id) DO UPDATE SET heard_at = now()`,
      [userId, trackId],
    );
    await client.query("INSERT INTO dig_days (user_id, day) VALUES ($1, $2) ON CONFLICT DO NOTHING", [userId, day]);
    if (ignored) {
      // Unavailable slots advance without taste evidence.
    } else if (action === "dig") {
      const existingSave = await client.query("SELECT 1 FROM saved_records WHERE user_id = $1 AND track_id = $2", [userId, trackId]);
      await client.query(
        "INSERT INTO saved_records (user_id, track_id) VALUES ($1, $2) ON CONFLICT DO NOTHING",
        [userId, trackId],
      );
      if (!existingSave.rowCount) {
        await client.query(
          "UPDATE crate_events SET created_save = true WHERE crate_id = $1 AND track_id = $2 AND undone = false",
          [row.id, trackId],
        );
      }
    } else if (!ignored) {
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
    const result = payload(updated, await loadDecisions(client, updated.id));
    if (options.requestId) {
      await writeReceipt(client, userId, options.requestId, action, row.id, fingerprint(action, trackId, listenSeconds, options), row.id);
    }
    return result;
  });
}

export async function undoAction(userId: string, timeZone: string, options: DecisionOptions = {}): Promise<CratePayload | ExtraBatchPayload> {
  const zone = normalizeTimeZone(timeZone);
  const day = localDayKey(zone);
  return withTransaction(async (client) => {
    await client.query("SELECT 1 FROM profiles WHERE user_id = $1 FOR UPDATE", [userId]);
    if (options.batchId) {
      const daily = await readCrate(client, userId, day, false);
      if (!daily || daily.id !== options.batchId) {
        return undoExtraAction(client, userId, options);
      }
    }
    await ensureCrateLocked(client, userId, day, zone);
    const row = await readCrate(client, userId, day, true);
    if (!row) throw new CrateError(500, "Could not lock today's crate");
    const last = await client.query<{ id: string; track_id: string; action: string; created_save: boolean }>(
      `SELECT id, track_id, action, created_save FROM crate_events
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
    if (event.action === "dig" && event.created_save) {
      await client.query("DELETE FROM saved_records WHERE user_id = $1 AND track_id = $2", [userId, event.track_id]);
    }
    await bumpTasteRevision(client, userId);
    await client.query("DELETE FROM heard_tracks WHERE user_id = $1 AND track_id = $2", [userId, event.track_id]);
    const updated = await readCrate(client, userId, day, false);
    if (!updated) throw new CrateError(500, "Could not reload today's crate");
    return payload(updated, await loadDecisions(client, updated.id));
  });
}

async function ensureCrateLocked(client: PoolClient, userId: string, day: string, zone: string) {
    const existing = await readCrate(client, userId, day, true);
  if (existing) return;
  const crateId = crypto.randomUUID();
  const drawn = await drawDailyPicks(client, userId, day, crateId, new Date());
  await client.query(
    `INSERT INTO daily_crates (id, user_id, day, track_ids, timezone, ranking_version, taste_revision, draw_seed)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
     ON CONFLICT (user_id, day) DO NOTHING`,
    [crateId, userId, day, drawn.ids, zone, drawn.rankingVersion, drawn.tasteRevision, drawn.seed],
  );
  await persistDrawnContext(client, userId, { crateId }, drawn.picks, drawn.catalog);
  await client.query(
    `INSERT INTO crate_history (user_id, day, track_ids)
     VALUES ($1, $2, $3)
     ON CONFLICT (user_id, day) DO NOTHING`,
    [userId, day, drawn.ids],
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

      await client.query("DELETE FROM pick_context WHERE crate_id = $1", [row.id]);
      const drawn = await drawDailyPicks(client, candidate.user_id, candidate.day, row.id, new Date());
      const trackIDs = drawn.ids;
      await persistDrawnContext(client, candidate.user_id, { crateId: row.id }, drawn.picks, drawn.catalog);
      await client.query("UPDATE daily_crates SET track_ids = $2, ranking_version = $3, taste_revision = $4, draw_seed = $5 WHERE id = $1", [row.id, trackIDs, drawn.rankingVersion, drawn.tasteRevision, drawn.seed]);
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

export type ExtraBatchPayload = {
  batchId: string;
  dateKey: string;
  trackIDs: string[];
  currentIndex: number;
  decisions: CrateDecision[];
  tasteRevision: number;
  currentRevision: number;
  exhausted: boolean;
};

export async function createExtras(
  userId: string,
  timeZone: string,
  requestId: string,
  count: number,
): Promise<ExtraBatchPayload> {
  const zone = normalizeTimeZone(timeZone);
  const day = localDayKey(zone);
  return withTransaction(async (client) => {
    await client.query("SELECT 1 FROM profiles WHERE user_id = $1 FOR UPDATE", [userId]);
    const existing = await client.query<{
      id: string;
      day: string;
      track_ids: string[];
      current_index: number;
      taste_revision: number | null;
      exhausted: boolean;
    }>("SELECT id, day::text, track_ids, current_index, taste_revision, exhausted FROM extra_batches WHERE user_id = $1 AND day = $2 ORDER BY created_at DESC LIMIT 1", [userId, day]);
    if (existing.rows[0]) return extraPayload(client, userId, existing.rows[0]);
    const base = await readCrate(client,userId,day,true);
    if (!base || !base.track_ids.length || base.current_index < base.track_ids.length)
      throw new CrateError(409,"Finish today's crate first.");
    const batchId = crypto.randomUUID();
    const drawn = await drawExtraPicks(client, userId, day, batchId, Math.min(count, 4), new Date());
    if (!drawn.ids.length) throw new CrateError(409,"Saving the remaining picks for tomorrow.");
    await client.query(
      `INSERT INTO extra_batches (
         id, user_id, day, timezone, request_id, track_ids, ranking_version, taste_revision, draw_seed, exhausted,pilot_grant
       ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,true)`,
      [batchId, userId, day, zone, requestId, drawn.ids, drawn.rankingVersion, drawn.tasteRevision, drawn.seed, drawn.exhausted],
    );
    await persistDrawnContext(client, userId, { extraBatchId: batchId }, drawn.picks, drawn.catalog);
    const revision = await currentRevision(client, userId);
    return {
      batchId,
      dateKey: day,
      trackIDs: drawn.ids,
      currentIndex: 0,
      decisions: [],
      tasteRevision: drawn.tasteRevision,
      currentRevision: revision,
      exhausted: drawn.exhausted,
    };
  });
}

export async function listExtras(userId: string, timeZone: string): Promise<ExtraBatchPayload[]> {
  const zone = normalizeTimeZone(timeZone);
  const day = localDayKey(zone);
  return withTransaction(async (client) => {
    const rows = await client.query<{
      id: string;
      day: string;
      track_ids: string[];
      current_index: number;
      taste_revision: number | null;
      exhausted: boolean;
    }>("SELECT id, day::text, track_ids, current_index, taste_revision, exhausted FROM extra_batches WHERE user_id = $1 AND day = $2 ORDER BY created_at ASC", [
      userId,
      day,
    ]);
    const payloads: ExtraBatchPayload[] = [];
    for (const row of rows.rows) payloads.push(await extraPayload(client, userId, row));
    return payloads;
  });
}

async function extraPayload(
  client: PoolClient,
  userId: string,
  row: { id: string; day: string; track_ids: string[]; current_index: number; taste_revision: number | null; exhausted: boolean },
): Promise<ExtraBatchPayload> {
  const decisions = await client.query<{ track_id: string; action: "dig" | "skip"; listen_seconds: number }>(
    `SELECT track_id, action, listen_seconds FROM crate_events
     WHERE extra_batch_id = $1 AND undone = false ORDER BY created_at ASC`,
    [row.id],
  );
  return {
    batchId: row.id,
    dateKey: row.day,
    trackIDs: row.track_ids,
    currentIndex: row.current_index,
    decisions: decisions.rows.map((item) => ({
      trackID: item.track_id,
      action: item.action,
      listenSeconds: item.listen_seconds,
    })),
    tasteRevision: Number(row.taste_revision ?? 0),
    currentRevision: await currentRevision(client, userId),
    exhausted: row.exhausted || row.track_ids.length === 0,
  };
}

export async function recordRevisit(
  userId: string,
  timeZone: string,
  trackId: string,
  playbackId?: string,
): Promise<void> {
  const saved = await query("SELECT 1 FROM saved_records WHERE user_id = $1 AND track_id = $2", [userId, trackId]);
  if (!saved.rowCount) throw new CrateError(404, "Track is not in the Dug library");
  await query(
    "UPDATE saved_records SET last_revisited_at = now() WHERE user_id = $1 AND track_id = $2",
    [userId, trackId],
  );
  if (!playbackId) return;
  const track = await query<{ artist_id: string; primary_genre: string; secondary_genre: string | null; descriptors: string[] }>(
    "SELECT artist_id, primary_genre, secondary_genre, descriptors FROM tracks WHERE id = $1",
    [trackId],
  );
  const day = localDayKey(normalizeTimeZone(timeZone));
  const features = track.rows[0];
  await query(
    `INSERT INTO revisit_events (id, user_id, playback_id, track_id, day, artist_id, genre_ids, tag_ids)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
     ON CONFLICT (user_id, playback_id) DO NOTHING`,
    [
      crypto.randomUUID(),
      userId,
      playbackId,
      trackId,
      day,
      features?.artist_id ?? null,
      [features?.primary_genre, features?.secondary_genre].filter(Boolean),
      features?.descriptors ?? [],
    ],
  );
}

function fingerprint(action: string, trackId: string, listenSeconds: number, options: DecisionOptions): string {
  return JSON.stringify({
    action,
    trackId,
    listenSeconds,
    batchId: options.batchId ?? null,
    expectedIndex: options.expectedIndex ?? null,
    unavailable: Boolean(options.unavailable),
  });
}

async function readReceipt(client: PoolClient, userId: string, requestId: string) {
  const row = await client.query<{ payload_fingerprint: string }>(
    "SELECT payload_fingerprint FROM request_receipts WHERE user_id = $1 AND request_id = $2",
    [userId, requestId],
  );
  return row.rows[0] ?? null;
}

async function writeReceipt(
  client: PoolClient,
  userId: string,
  requestId: string,
  operation: string,
  target: string,
  payloadFingerprint: string,
  resultRef: string,
) {
  await client.query(
    `INSERT INTO request_receipts (user_id, request_id, operation, target, payload_fingerprint, result_ref)
     VALUES ($1,$2,$3,$4,$5,$6)
     ON CONFLICT DO NOTHING`,
    [userId, requestId, operation, target, payloadFingerprint, resultRef],
  );
}

async function latestBatchState(client: PoolClient, userId: string, day: string, batchId?: string) {
  if (batchId) {
    const extra = await client.query<{
      id: string;
      day: string;
      track_ids: string[];
      current_index: number;
      taste_revision: number | null;
      exhausted: boolean;
    }>("SELECT id, day::text, track_ids, current_index, taste_revision, exhausted FROM extra_batches WHERE user_id = $1 AND id = $2", [
      userId,
      batchId,
    ]);
    if (extra.rows[0]) return extraPayload(client, userId, extra.rows[0]);
  }
  const row = await readCrate(client, userId, day, false);
  if (!row) throw new CrateError(404, "Batch not found");
  return payload(row, await loadDecisions(client, row.id));
}

async function recordExtraAction(
  client: PoolClient,
  userId: string,
  day: string,
  trackId: string,
  action: "dig" | "skip",
  listenSeconds: number,
  options: DecisionOptions,
): Promise<ExtraBatchPayload> {
  const batch = await client.query<{
    id: string;
    day: string;
    track_ids: string[];
    current_index: number;
    taste_revision: number | null;
    exhausted: boolean;
  }>("SELECT id, day::text, track_ids, current_index, taste_revision, exhausted FROM extra_batches WHERE user_id = $1 AND id = $2 FOR UPDATE", [
    userId,
    options.batchId,
  ]);
  const row = batch.rows[0];
  if (!row) throw new CrateError(404, "Batch not found");
  if (!row.track_ids.includes(trackId)) throw new CrateError(409, "That track is not in this extras batch");
  if (row.current_index >= row.track_ids.length) throw new CrateError(409, "This extras batch is already finished");
  if (row.track_ids[row.current_index] !== trackId) throw new CrateError(409, "That track is not the current extras pick");
  if (options.expectedIndex != null && options.expectedIndex !== row.current_index) {
    throw new CrateError(409, "That extras position is stale");
  }
  const context = await client.query<{ id: string; playable_seconds: number | null }>(
    "SELECT id, playable_seconds FROM pick_context WHERE extra_batch_id = $1 AND track_id = $2",
    [row.id, trackId],
  );
  const playable = context.rows[0]?.playable_seconds;
  const clamped = playable && Number.isFinite(playable) ? Math.min(listenSeconds, playable) : listenSeconds;
  await client.query(
    `INSERT INTO crate_events (id, user_id, track_id, day, action, listen_seconds, extra_batch_id, request_id, pick_context_id, playable_seconds, ignored_for_learning)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
    [
      crypto.randomUUID(),
      userId,
      trackId,
      day,
      action,
      clamped,
      row.id,
      options.requestId ?? null,
      context.rows[0]?.id ?? null,
      playable ?? null,
      Boolean(options.unavailable),
    ],
  );
  if (!options.unavailable) {
    await bumpTasteRevision(client, userId);
    if (action === "dig") {
      await client.query("INSERT INTO saved_records (user_id, track_id) VALUES ($1, $2) ON CONFLICT DO NOTHING", [userId, trackId]);
    }
  }
  await client.query("UPDATE extra_batches SET current_index = current_index + 1 WHERE id = $1", [row.id]);
  if (options.requestId) {
    await writeReceipt(client, userId, options.requestId, action, row.id, fingerprint(action, trackId, listenSeconds, options), row.id);
  }
  const updated = await client.query<{
    id: string;
    day: string;
    track_ids: string[];
    current_index: number;
    taste_revision: number | null;
    exhausted: boolean;
  }>("SELECT id, day::text, track_ids, current_index, taste_revision, exhausted FROM extra_batches WHERE id = $1", [row.id]);
  return extraPayload(client, userId, updated.rows[0]);
}

async function undoExtraAction(client: PoolClient, userId: string, options: DecisionOptions): Promise<ExtraBatchPayload> {
  const batch = await client.query<{
    id: string;
    day: string;
    track_ids: string[];
    current_index: number;
    taste_revision: number | null;
    exhausted: boolean;
  }>("SELECT id, day::text, track_ids, current_index, taste_revision, exhausted FROM extra_batches WHERE user_id = $1 AND id = $2 FOR UPDATE", [
    userId,
    options.batchId,
  ]);
  const row = batch.rows[0];
  if (!row) throw new CrateError(404, "Batch not found");
  const last = await client.query<{ id: string; track_id: string; action: string }>(
    `SELECT id, track_id, action FROM crate_events
     WHERE extra_batch_id = $1 AND undone = false
     ORDER BY created_at DESC LIMIT 1`,
    [row.id],
  );
  const event = last.rows[0];
  if (!event) return extraPayload(client, userId, row);
  if (options.decisionId && options.decisionId !== event.id) throw new CrateError(409, "That undo does not match the latest extras decision");
  await client.query("UPDATE crate_events SET undone = true WHERE id = $1", [event.id]);
  await client.query("UPDATE extra_batches SET current_index = GREATEST(0, current_index - 1) WHERE id = $1", [row.id]);
  if (event.action === "dig") {
    await client.query("DELETE FROM saved_records WHERE user_id = $1 AND track_id = $2", [userId, event.track_id]);
  }
  await bumpTasteRevision(client, userId);
  const updated = await client.query<{
    id: string;
    day: string;
    track_ids: string[];
    current_index: number;
    taste_revision: number | null;
    exhausted: boolean;
  }>("SELECT id, day::text, track_ids, current_index, taste_revision, exhausted FROM extra_batches WHERE id = $1", [row.id]);
  return extraPayload(client, userId, updated.rows[0]);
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
