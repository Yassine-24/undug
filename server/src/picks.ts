import crypto from "node:crypto";
import type { PoolClient } from "pg";
import { query } from "./db.js";
import { dailyCount, drawPersonalized, type RankArtist, type RankTrack } from "./ranking.js";
import {
  RANKING_VERSION,
  buildTasteProfile,
  featureIds,
  personalizedPicksEnabled,
  type MatchCategory,
  type TasteEvent,
  type TasteTrack,
} from "./taste.js";
import { historySource } from "./historySource.js";

export async function bumpTasteRevision(client: PoolClient, userId: string) {
  await client.query("UPDATE profiles SET taste_revision = taste_revision + 1 WHERE user_id = $1", [userId]);
}

export async function currentRevision(client: PoolClient, userId: string): Promise<number> {
  const row = await client.query<{ taste_revision: string | number }>(
    "SELECT taste_revision FROM profiles WHERE user_id = $1",
    [userId],
  );
  return Number(row.rows[0]?.taste_revision ?? 0);
}

export async function drawDailyPicks(
  client: PoolClient,
  userId: string,
  day: string,
  crateId: string,
  now: Date,
): Promise<{ ids: string[]; rankingVersion: string | null; tasteRevision: number; seed: string | null; picks?: Array<RankTrack & { category?: "close" | "adjacent" | "wildcard" | null; exposure?: boolean }>; catalog?: Array<RankTrack & { durationSeconds?: number }> }> {
  const catalog = await loadCatalog(client);
  const count = dailyCount(new Set(catalog.tracks.filter((track) => track.status === "approved").map((track) => track.artistId)).size);
  if (!personalizedPicksEnabled()) {
    const { buildCrate } = await import("./ranking.js");
    const profile = await loadLegacyProfile(client, userId);
    const picks = buildCrate({
      ...profile,
      artists: catalog.artists,
      tracks: catalog.tracks,
      count,
      now,
      dayKey: day,
    });
    return { ids: picks.map((track) => track.id), rankingVersion: "legacy", tasteRevision: await currentRevision(client, userId), seed: day, picks, catalog: catalog.tracks };
  }
  const profile = await loadTasteForUser(client, userId, now);
  const seed = `${userId}|${day}|${crateId}|${RANKING_VERSION}`;
  const picks = drawPersonalized({
    artists: catalog.artists,
    tracks: catalog.tracks,
    blocked: profile.blocked,
    heard: profile.heard,
    excludedTrackIDs: new Set(),
    excludedArtistIDs: new Set(),
    count,
    now,
    seed,
    profile: profile.taste,
    catalogForSimilarity: catalog.tracks,
  });
  return {
    ids: picks.map((track) => track.id),
    rankingVersion: RANKING_VERSION,
    tasteRevision: await currentRevision(client, userId),
    seed,
    picks,
    catalog: catalog.tracks,
  };
}

export async function drawExtraPicks(
  client: PoolClient,
  userId: string,
  day: string,
  batchId: string,
  count: number,
  now: Date,
): Promise<{ ids: string[]; exhausted: boolean; rankingVersion: string; tasteRevision: number; seed: string; picks: Array<RankTrack & { category?: "close" | "adjacent" | "wildcard" | null; exposure?: boolean }>; catalog: Array<RankTrack & { durationSeconds?: number }> }> {
  const catalog = await loadCatalog(client);
  const assigned = await assignedToday(client, userId, day);
  const profile = await loadTasteForUser(client, userId, now);
  const fresh = catalog.tracks.filter(t => t.status === "approved" && !profile.blocked.has(t.artistId)
    && !assigned.tracks.has(t.id) && !profile.heard[t.id]);
  // Reserve a full daily crate of fresh artists before releasing extras.
  const freshArtists = new Set(fresh.map(t => t.artistId)).size;
  count = Math.min(count, Math.max(0, freshArtists - dailyCount(freshArtists)));
  const seed = `${userId}|${day}|${batchId}|${RANKING_VERSION}`;
  const picks = count > 0 && personalizedPicksEnabled()
    ? drawPersonalized({
        artists: catalog.artists,
        tracks: fresh,
        blocked: profile.blocked,
        heard: profile.heard,
        excludedTrackIDs: assigned.tracks,
        excludedArtistIDs: assigned.artists,
        count,
        now,
        seed,
        profile: profile.taste,
        catalogForSimilarity: catalog.tracks,
      })
    : [];
  return {
    ids: picks.map((track) => track.id),
    exhausted: picks.length < count,
    rankingVersion: personalizedPicksEnabled() ? RANKING_VERSION : "legacy",
    tasteRevision: await currentRevision(client, userId),
    seed,
    picks,
    catalog: catalog.tracks,
  };
}

export async function persistDrawnContext(
  client: PoolClient,
  userId: string,
  parent: { crateId?: string; extraBatchId?: string },
  picks: Array<RankTrack & { category?: "close" | "adjacent" | "wildcard" | null; exposure?: boolean }> | undefined,
  catalog: Array<RankTrack & { durationSeconds?: number }> | undefined,
) {
  if (!picks?.length) return;
  await persistPickContext(client, userId, parent, picks, catalog ?? picks);
}

async function loadCatalog(client: PoolClient) {
  const artists = await client.query<{ id: string; weekly_listeners: number }>("SELECT id, weekly_listeners FROM artists");
  const tracks = await client.query<{
    id: string;
    artist_id: string;
    primary_genre: string;
    secondary_genre: string | null;
    descriptors: string[];
    status: string;
    duration_seconds: number;
  }>("SELECT id, artist_id, primary_genre, secondary_genre, descriptors, status, duration_seconds FROM tracks WHERE $1=ANY(territories)",[process.env.PILOT_MARKET ?? "US"]);
  return {
    artists: artists.rows.map((row) => ({ id: row.id, weeklyListeners: row.weekly_listeners })) as RankArtist[],
    tracks: tracks.rows.map((row) => ({
      id: row.id,
      artistId: row.artist_id,
      primaryGenre: row.primary_genre,
      secondaryGenre: row.secondary_genre,
      descriptors: row.descriptors ?? [],
      status: row.status,
      durationSeconds: row.duration_seconds,
    })) as Array<RankTrack & { durationSeconds: number }>,
  };
}

async function loadLegacyProfile(client: PoolClient, userId: string) {
  const profile = await client.query<{
    favorite_genres: string[];
    favorite_artist_ids: string[];
    personalization: boolean;
  }>("SELECT favorite_genres, favorite_artist_ids, personalization FROM profiles WHERE user_id = $1", [userId]);
  const saved = await client.query<{ track_id: string }>("SELECT track_id FROM saved_records WHERE user_id = $1", [userId]);
  const follows = await client.query<{ artist_id: string }>("SELECT artist_id FROM follows WHERE user_id = $1", [userId]);
  const blocks = await client.query<{ artist_id: string }>("SELECT artist_id FROM blocks WHERE user_id = $1", [userId]);
  const skips = await client.query<{ genre: string; count: number }>("SELECT genre, count FROM skip_counts WHERE user_id = $1", [userId]);
  const heard = await client.query<{ track_id: string; heard_at: Date }>("SELECT track_id, heard_at FROM heard_tracks WHERE user_id = $1", [userId]);
  return {
    favoriteGenres: profile.rows[0]?.favorite_genres ?? [],
    favoriteArtistIDs: profile.rows[0]?.favorite_artist_ids ?? [],
    savedTrackIDs: saved.rows.map((row) => row.track_id),
    follows: new Set(follows.rows.map((row) => row.artist_id)),
    blocked: new Set(blocks.rows.map((row) => row.artist_id)),
    skipCounts: Object.fromEntries(skips.rows.map((row) => [row.genre, row.count])),
    heard: Object.fromEntries(heard.rows.map((row) => [row.track_id, row.heard_at])),
    personalization: profile.rows[0]?.personalization ?? true,
    excludedTrackIDs: new Set<string>(),
    excludedArtistIDs: new Set<string>(),
  };
}

export async function loadTasteForUser(client: PoolClient, userId: string, now: Date) {
  const profile = await client.query<{
    favorite_genres: string[];
    favorite_artist_ids: string[];
    personalization: boolean;
    learning_started_at: Date | null;
  }>("SELECT favorite_genres, favorite_artist_ids, personalization, learning_started_at FROM profiles WHERE user_id = $1", [userId]);
  const blocks = await client.query<{ artist_id: string }>("SELECT artist_id FROM blocks WHERE user_id = $1", [userId]);
  const heard = await client.query<{ track_id: string; heard_at: Date }>("SELECT track_id, heard_at FROM heard_tracks WHERE user_id = $1", [userId]);
  const events = await loadEvents(client, userId, profile.rows[0]?.learning_started_at ?? null);
  const taste = await buildTasteProfile({
    userId,
    favoriteGenres: profile.rows[0]?.favorite_genres ?? [],
    favoriteArtistIDs: profile.rows[0]?.favorite_artist_ids ?? [],
    learningEnabled: profile.rows[0]?.personalization ?? true,
    events,
    now,
    history: await historySource.load(userId),
  });
  return {
    taste,
    blocked: new Set(blocks.rows.map((row) => row.artist_id)),
    heard: Object.fromEntries(heard.rows.map((row) => [row.track_id, row.heard_at])),
  };
}

async function loadEvents(client: PoolClient, userId: string, learningStartedAt: Date | null): Promise<TasteEvent[]> {
  const decisions = await client.query<{
    id: string;
    track_id: string;
    action: "dig" | "skip";
    listen_seconds: number;
    created_at: Date;
    day: string;
    undone: boolean;
    category: MatchCategory | null;
    genre_ids: string[] | null;
    tag_ids: string[] | null;
    artist_id: string | null;
    playable_seconds: number | null;
    duration_seconds: number | null;
    primary_genre: string | null;
    secondary_genre: string | null;
    descriptors: string[] | null;
    track_artist: string | null;
  }>(
    `SELECT e.id, e.track_id, e.action, e.listen_seconds, e.created_at, e.day::text, e.undone,
            p.category, p.genre_ids, p.tag_ids, p.artist_id, COALESCE(e.playable_seconds, p.playable_seconds) AS playable_seconds,
            t.duration_seconds, t.primary_genre, t.secondary_genre, t.descriptors, t.artist_id AS track_artist
     FROM crate_events e
     LEFT JOIN pick_context p ON p.id = e.pick_context_id
     LEFT JOIN tracks t ON t.id = e.track_id
     WHERE e.user_id = $1
       AND COALESCE(e.ignored_for_learning, false) = false
       AND ($2::timestamptz IS NULL OR e.created_at >= $2)
     ORDER BY e.created_at ASC, e.id ASC`,
    [userId, learningStartedAt],
  );
  const follows = await client.query<{ artist_id: string; created_at: Date }>(
    "SELECT artist_id, created_at FROM follows WHERE user_id = $1",
    [userId],
  );
  const revisits = await client.query<{
    id: string;
    track_id: string;
    occurred_at: Date;
    day: string;
    artist_id: string | null;
    genre_ids: string[];
    tag_ids: string[];
  }>("SELECT id, track_id, occurred_at, day::text, artist_id, genre_ids, tag_ids FROM revisit_events WHERE user_id = $1 ORDER BY occurred_at ASC", [userId]);

  const events: TasteEvent[] = decisions.rows.map((row) => {
    const features = row.genre_ids?.length
      ? { genres: row.genre_ids, tags: row.tag_ids ?? [] }
      : featureIds({
          primaryGenre: row.primary_genre ?? "rap",
          secondaryGenre: row.secondary_genre,
          descriptors: row.descriptors ?? [],
        });
    return {
      id: row.id,
      kind: row.action,
      trackId: row.track_id,
      artistId: row.artist_id ?? row.track_artist ?? "",
      genres: features.genres,
      tags: features.tags,
      listenSeconds: row.listen_seconds,
      durationSeconds: row.playable_seconds ?? row.duration_seconds,
      at: row.created_at,
      dayKey: row.day,
      category: row.category,
      undone: row.undone,
    };
  });
  for (const follow of follows.rows) {
    if (learningStartedAt && follow.created_at < learningStartedAt) continue;
    const catalog = await client.query<TasteTrack & { artist_id: string; primary_genre: string; secondary_genre: string | null; descriptors: string[] }>(
      "SELECT id, artist_id, primary_genre, secondary_genre, descriptors FROM tracks WHERE artist_id = $1 AND status = 'approved'",
      [follow.artist_id],
    );
    const genres = unique(catalog.rows.flatMap((track) => featureIds({
      primaryGenre: track.primary_genre,
      secondaryGenre: track.secondary_genre,
      descriptors: track.descriptors ?? [],
    }).genres));
    const tags = unique(catalog.rows.flatMap((track) => featureIds({
      primaryGenre: track.primary_genre,
      secondaryGenre: track.secondary_genre,
      descriptors: track.descriptors ?? [],
    }).tags));
    events.push({
      id: `follow:${follow.artist_id}`,
      kind: "follow",
      artistId: follow.artist_id,
      genres,
      tags,
      at: follow.created_at,
      dayKey: follow.created_at.toISOString().slice(0, 10),
    });
  }
  for (const revisit of revisits.rows) {
    events.push({
      id: revisit.id,
      kind: "revisit",
      trackId: revisit.track_id,
      artistId: revisit.artist_id ?? "",
      genres: revisit.genre_ids ?? [],
      tags: revisit.tag_ids ?? [],
      at: revisit.occurred_at,
      dayKey: revisit.day,
    });
  }
  return events.sort((a, b) => a.at.getTime() - b.at.getTime() || a.id.localeCompare(b.id));
}

async function assignedToday(client: PoolClient, userId: string, day: string) {
  const daily = await client.query<{ track_ids: string[] }>(
    "SELECT track_ids FROM daily_crates WHERE user_id = $1 AND day = $2",
    [userId, day],
  );
  const extras = await client.query<{ track_ids: string[] }>(
    "SELECT track_ids FROM extra_batches WHERE user_id = $1 AND day = $2",
    [userId, day],
  );
  const tracks = new Set<string>([...(daily.rows[0]?.track_ids ?? []), ...extras.rows.flatMap((row) => row.track_ids)]);
  const artists = new Set<string>();
  if (tracks.size) {
    const rows = await client.query<{ artist_id: string }>("SELECT artist_id FROM tracks WHERE id = ANY($1::text[])", [Array.from(tracks)]);
    for (const row of rows.rows) artists.add(row.artist_id);
  }
  return { tracks, artists };
}

async function persistPickContext(
  client: PoolClient,
  userId: string,
  parent: { crateId?: string; extraBatchId?: string },
  picks: Array<RankTrack & { category?: MatchCategory | null; exposure?: boolean }>,
  catalog: Array<RankTrack & { durationSeconds?: number }>,
) {
  for (const [position, pick] of picks.entries()) {
    const track = catalog.find((item) => item.id === pick.id) ?? pick;
    const features = featureIds(track);
    await client.query(
      `INSERT INTO pick_context (
         id, user_id, crate_id, extra_batch_id, position, track_id, artist_id,
         genre_ids, tag_ids, playable_seconds, category, exposure
       ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
      [
        crypto.randomUUID(),
        userId,
        parent.crateId ?? null,
        parent.extraBatchId ?? null,
        position,
        pick.id,
        pick.artistId,
        features.genres,
        features.tags,
        ("durationSeconds" in track ? track.durationSeconds : undefined) ?? 30,
        pick.category ?? null,
        Boolean(pick.exposure),
      ],
    );
  }
}

function unique(values: string[]): string[] {
  return [...new Set(values)];
}
