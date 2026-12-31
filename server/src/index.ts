import "dotenv/config";
import crypto from "node:crypto";
import Fastify from "fastify";
import cors from "@fastify/cors";
import multipart from "@fastify/multipart";
import { pool, query } from "./db.js";
import {
  hashPassword,
  hashToken,
  requireRole,
  requireUser,
  signToken,
  userFromRequest,
  verifyPassword,
  type AuthUser,
  type Role,
} from "./auth.js";
import { createMediaStore, signMediaURL, verifyMediaSignature } from "./storage.js";
import { timeZoneFromRequest } from "./day.js";
import {
  CrateError,
  crateHistory,
  diggingStreak,
  ensureCrate,
  openCrate,
  recordAction,
  recordRevisit,
  rememberTimeZone,
  createExtras,
  listExtras,
  undoAction,
} from "./crate.js";
import { bumpTasteRevision } from "./picks.js";

const app = Fastify({ logger: process.env.UNDUG_NO_LISTEN !== "1", bodyLimit: 25 * 1024 * 1024 });
const media = createMediaStore();
const port = Number(process.env.PORT ?? 8787);

const corsOrigins = (process.env.CORS_ORIGIN ?? "http://localhost:5173")
  .split(",")
  .map((origin) => origin.trim())
  .filter(Boolean);

await app.register(cors, {
  origin: corsOrigins,
  credentials: true,
});
await app.register(multipart, { limits: { fileSize: 20 * 1024 * 1024 } });

app.get("/health", async () => {
  await query("SELECT 1");
  return { ok: true };
});

app.post("/auth/signup", async (request, reply) => {
  const body = request.body as {
    email?: string;
    username?: string;
    password?: string;
    ageConfirmed?: boolean;
    role?: string;
  };
  const email = body.email?.trim().toLowerCase() ?? "";
  const username = body.username?.trim() ?? "";
  const password = body.password ?? "";
  const role: Role = body.role === "artist" ? "artist" : "listener";
  if (!body.ageConfirmed) return reply.code(400).send({ error: "Confirm you are 18 or older" });
  if (!email.includes("@") || username.length < 2 || password.length < 8) {
    return reply.code(400).send({ error: "Email, username, and a password of at least 8 characters are required" });
  }
  const id = crypto.randomUUID();
  try {
    await query(
      "INSERT INTO users (id, email, username, password_hash, role) VALUES ($1, $2, $3, $4, $5)",
      [id, email, username, await hashPassword(password), role],
    );
    await query("INSERT INTO profiles (user_id, onboarding_complete) VALUES ($1, $2)", [id, false]);
    if (role === "artist") {
      await createArtistForUser(id, username);
    }
  } catch {
    return reply.code(409).send({ error: "That email or username is already taken" });
  }
  const user = { id, email, username, role, banned: false };
  return { token: signToken(user), user: publicUser(user) };
});

app.post("/auth/login", async (request, reply) => {
  const body = request.body as { email?: string; password?: string };
  const email = body.email?.trim().toLowerCase() ?? "";
  const result = await query<{ id: string; email: string; username: string; role: Role; banned: boolean; password_hash: string }>(
    "SELECT id, email, username, role, banned, password_hash FROM users WHERE email = $1",
    [email],
  );
  const row = result.rows[0];
  if (!row || !(await verifyPassword(body.password ?? "", row.password_hash))) {
    return reply.code(401).send({ error: "Email or password is incorrect" });
  }
  if (row.banned) return reply.code(403).send({ error: "This account is banned" });
  const user = { id: row.id, email: row.email, username: row.username, role: row.role, banned: row.banned };
  return { token: signToken(user), user: publicUser(user) };
});

app.post("/auth/reset-request", async (request) => {
  const email = ((request.body as { email?: string }).email ?? "").trim().toLowerCase();
  const found = await query<{ id: string }>("SELECT id FROM users WHERE email = $1", [email]);
  if (found.rows[0]) {
    const token = crypto.randomBytes(24).toString("hex");
    await query(
      "INSERT INTO password_resets (id, user_id, token_hash, expires_at) VALUES ($1, $2, $3, now() + interval '1 hour')",
      [crypto.randomUUID(), found.rows[0].id, hashToken(token)],
    );
    request.log.info({ email }, "password reset requested");
    if (process.env.NODE_ENV !== "production") {
      return { ok: true, resetToken: token };
    }
  }
  return { ok: true };
});

app.post("/auth/reset", async (request, reply) => {
  const body = request.body as { token?: string; password?: string };
  if (!body.token || !body.password || body.password.length < 8) {
    return reply.code(400).send({ error: "A reset token and a new password are required" });
  }
  const found = await query<{ id: string; user_id: string }>(
    "SELECT id, user_id FROM password_resets WHERE token_hash = $1 AND used = false AND expires_at > now()",
    [hashToken(body.token)],
  );
  const row = found.rows[0];
  if (!row) return reply.code(400).send({ error: "That reset link is invalid or expired" });
  await query("UPDATE users SET password_hash = $1 WHERE id = $2", [await hashPassword(body.password), row.user_id]);
  await query("UPDATE password_resets SET used = true WHERE id = $1", [row.id]);
  return { ok: true };
});

app.delete("/auth/account", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const result = await deleteAccountData(user.id);
  if (result === "not-found") return reply.code(404).send({ error: "Account not found" });
  if (result === "last-admin") {
    return reply.code(409).send({ error: "The last administrator account can't be deleted." });
  }
  return { ok: true };
});

app.get("/auth/username-available", async (request, reply) => {
  const username = String((request.query as { username?: string }).username ?? "").trim();
  if (username.length < 2) return reply.code(400).send({ error: "Username must be at least 2 characters", available: false });
  const user = await userFromRequestSafe(request);
  const existing = await query<{ id: string }>("SELECT id FROM users WHERE lower(username) = lower($1)", [username]);
  const taken = Boolean(existing.rows[0] && existing.rows[0].id !== user?.id);
  return { available: !taken };
});

app.get("/me", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  return accountSnapshot(user, request);
});

app.get("/state", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  return accountSnapshot(user, request);
});

app.put("/profile", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const body = request.body as {
    favoriteGenres?: string[];
    favoriteArtistIds?: string[];
    personalization?: boolean;
    onboardingComplete?: boolean;
    notificationsEnabled?: boolean;
    displayName?: string;
    username?: string;
    bio?: string;
    timezone?: string;
    artistView?: boolean;
  };
  if (body.username !== undefined) {
    const username = body.username.trim();
    if (username.length < 2) return reply.code(400).send({ error: "Username must be at least 2 characters" });
    const taken = await query<{ id: string }>("SELECT id FROM users WHERE lower(username) = lower($1) AND id <> $2", [username, user.id]);
    if (taken.rows[0]) return reply.code(409).send({ error: "That username is taken" });
    await query("UPDATE users SET username = $2 WHERE id = $1", [user.id, username]);
  }
  await query(
    `UPDATE profiles SET
      favorite_genres = COALESCE($2, favorite_genres),
      favorite_artist_ids = COALESCE($3, favorite_artist_ids),
      personalization = COALESCE($4, personalization),
      onboarding_complete = COALESCE($5, onboarding_complete),
      notifications_enabled = COALESCE($6, notifications_enabled),
      display_name = COALESCE($7, display_name),
      bio = COALESCE($8, bio),
      timezone = COALESCE($9, timezone),
      artist_view = COALESCE($10, artist_view)
     WHERE user_id = $1`,
    [
      user.id,
      body.favoriteGenres ?? null,
      body.favoriteArtistIds ?? null,
      body.personalization ?? null,
      body.onboardingComplete ?? null,
      body.notificationsEnabled ?? null,
      body.displayName ?? null,
      body.bio ?? null,
      body.timezone ?? null,
      body.artistView ?? null,
    ],
  );
  if (body.favoriteGenres || body.favoriteArtistIds || body.personalization !== undefined) {
    const client = await pool.connect();
    try {
      await bumpTasteRevision(client, user.id);
    } finally {
      client.release();
    }
  }
  return { profile: await loadProfile(user.id), user: publicUser({ ...user, username: body.username?.trim() || user.username }) };
});

app.post("/profile/photo", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const file = await request.file();
  if (!file) return reply.code(400).send({ error: "Photo required" });
  const bytes = await file.toBuffer();
  const key = `profiles/${user.id}/${crypto.randomUUID()}.jpg`;
  await media.put(key, bytes, file.mimetype || "image/jpeg");
  await query("UPDATE profiles SET photo_key = $2 WHERE user_id = $1", [user.id, key]);
  return { profile: await loadProfile(user.id) };
});

app.get("/catalog", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  return loadCatalog(user.id);
});

app.get("/crate/today", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const timeZone = await zoneFor(user.id, request);
  return ensureCrate(user.id, timeZone);
});

app.post("/crate/open", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const timeZone = await zoneFor(user.id, request);
  await openCrate(user.id, timeZone);
  return { ok: true };
});

app.post("/crate/dig", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const body = request.body as { trackId?: string; listenSeconds?: number; requestId?: string; batchId?: string; expectedIndex?: number };
  if (!body.trackId) return reply.code(400).send({ error: "trackId required" });
  if (body.listenSeconds != null && (!Number.isFinite(body.listenSeconds) || body.listenSeconds < 0)) {
    return reply.code(400).send({ error: "listenSeconds must be a finite non-negative number" });
  }
  try {
    return await recordAction(user.id, await zoneFor(user.id, request), body.trackId, "dig", body.listenSeconds ?? 0, {
      requestId: body.requestId,
      batchId: body.batchId,
      expectedIndex: body.expectedIndex,
    });
  } catch (error) {
    return sendCrateError(reply, error);
  }
});

app.post("/crate/skip", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const body = request.body as { trackId?: string; listenSeconds?: number; requestId?: string; batchId?: string; expectedIndex?: number; unavailable?: boolean };
  if (!body.trackId) return reply.code(400).send({ error: "trackId required" });
  if (body.listenSeconds != null && (!Number.isFinite(body.listenSeconds) || body.listenSeconds < 0)) {
    return reply.code(400).send({ error: "listenSeconds must be a finite non-negative number" });
  }
  try {
    return await recordAction(user.id, await zoneFor(user.id, request), body.trackId, "skip", body.listenSeconds ?? 0, {
      requestId: body.requestId,
      batchId: body.batchId,
      expectedIndex: body.expectedIndex,
      unavailable: body.unavailable,
    });
  } catch (error) {
    return sendCrateError(reply, error);
  }
});

app.post("/crate/undo", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  try {
    const body = (request.body ?? {}) as { requestId?: string; batchId?: string; decisionId?: string };
    return await undoAction(user.id, await zoneFor(user.id, request), {
      requestId: body.requestId,
      batchId: body.batchId,
      decisionId: body.decisionId,
    });
  } catch (error) {
    return sendCrateError(reply, error);
  }
});

app.get("/crate/history", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  return { history: await crateHistory(user.id) };
});

app.post("/crate/extras", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  if (process.env.PERSONALIZED_EXTRAS === "0") return reply.code(503).send({ error: "Extras are paused" });
  const body = request.body as { requestId?: string; count?: number };
  if (!body.requestId) return reply.code(400).send({ error: "requestId required" });
  const count = body.count ?? 8;
  if (!Number.isInteger(count) || count < 1 || count > 8) return reply.code(400).send({ error: "count must be from 1 to 8" });
  try {
    return await createExtras(user.id, await zoneFor(user.id, request), body.requestId, count);
  } catch (error) {
    return sendCrateError(reply, error);
  }
});

app.get("/crate/extras", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  return { batches: await listExtras(user.id, await zoneFor(user.id, request)) };
});

app.post("/dug/:trackId", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const trackId = (request.params as { trackId: string }).trackId;
  await query(
    "INSERT INTO saved_records (user_id, track_id) VALUES ($1, $2) ON CONFLICT DO NOTHING",
    [user.id, trackId],
  );
  return { ok: true };
});

app.delete("/dug/:trackId", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const trackId = (request.params as { trackId: string }).trackId;
  await query("DELETE FROM saved_records WHERE user_id = $1 AND track_id = $2", [user.id, trackId]);
  return { ok: true };
});

app.get("/dug", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const rows = await query<{ track_id: string; saved_at: Date; last_revisited_at: Date | null }>(
    "SELECT track_id, saved_at, last_revisited_at FROM saved_records WHERE user_id = $1 ORDER BY saved_at DESC",
    [user.id],
  );
  return {
    saved: rows.rows.map((row) => ({
      trackID: row.track_id,
      savedAt: row.saved_at,
      lastRevisitedAt: row.last_revisited_at,
    })),
  };
});

app.post("/dug/:trackId/revisit", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const trackId = (request.params as { trackId: string }).trackId;
  const playbackId = (request.body as { playbackId?: string } | undefined)?.playbackId;
  try {
    await recordRevisit(user.id, await zoneFor(user.id, request), trackId, playbackId);
    return { ok: true };
  } catch (error) {
    return sendCrateError(reply, error);
  }
});

app.get("/follows", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const rows = await query<{ artist_id: string }>("SELECT artist_id FROM follows WHERE user_id = $1", [user.id]);
  return { follows: rows.rows.map((row) => row.artist_id) };
});

app.post("/follows/:artistId", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const artistId = (request.params as { artistId: string }).artistId;
  const inserted = await query(
    "INSERT INTO follows (user_id, artist_id) VALUES ($1, $2) ON CONFLICT DO NOTHING RETURNING artist_id",
    [user.id, artistId],
  );
  if (inserted.rowCount) {
    const client = await pool.connect();
    try {
      await bumpTasteRevision(client, user.id);
    } finally {
      client.release();
    }
  }
  return { ok: true };
});

app.delete("/follows/:artistId", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const deleted = await query("DELETE FROM follows WHERE user_id = $1 AND artist_id = $2 RETURNING artist_id", [
    user.id,
    (request.params as { artistId: string }).artistId,
  ]);
  if (deleted.rowCount) {
    const client = await pool.connect();
    try {
      await bumpTasteRevision(client, user.id);
    } finally {
      client.release();
    }
  }
  return { ok: true };
});

app.get("/blocks", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const rows = await query<{ artist_id: string }>("SELECT artist_id FROM blocks WHERE user_id = $1", [user.id]);
  return { blocks: rows.rows.map((row) => row.artist_id) };
});

app.post("/blocks/:artistId", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const artistId = (request.params as { artistId: string }).artistId;
  await query("INSERT INTO blocks (user_id, artist_id) VALUES ($1, $2) ON CONFLICT DO NOTHING", [user.id, artistId]);
  await query("DELETE FROM follows WHERE user_id = $1 AND artist_id = $2", [user.id, artistId]);
  return { ok: true };
});

app.delete("/blocks/:artistId", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  await query("DELETE FROM blocks WHERE user_id = $1 AND artist_id = $2", [
    user.id,
    (request.params as { artistId: string }).artistId,
  ]);
  return { ok: true };
});

app.post("/reports", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const body = request.body as { kind?: string; targetId?: string; details?: string };
  if (!body.kind || !body.targetId) return reply.code(400).send({ error: "kind and targetId required" });
  const id = crypto.randomUUID();
  await query(
    "INSERT INTO reports (id, user_id, kind, target_id, details) VALUES ($1, $2, $3, $4, $5)",
    [id, user.id, body.kind, body.targetId, body.details ?? ""],
  );
  return { id };
});

app.post("/listens", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const body = request.body as { trackId?: string; artistId?: string; activeSeconds?: number };
  if (!body.trackId || !body.artistId) return reply.code(400).send({ error: "trackId and artistId required" });
  await query(
    "INSERT INTO listen_events (id, user_id, track_id, artist_id, active_seconds) VALUES ($1, $2, $3, $4, $5)",
    [crypto.randomUUID(), user.id, body.trackId, body.artistId, body.activeSeconds ?? 0],
  );
  return { ok: true };
});

app.get("/artists/:id/stats", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const artistId = (request.params as { id: string }).id;
  const follows = await query<{ count: string }>("SELECT count(*)::text AS count FROM follows WHERE artist_id = $1", [artistId]);
  const tracks = await query<{ id: string; title: string }>(
    "SELECT id, title FROM tracks WHERE artist_id = $1 AND status = 'approved'",
    [artistId],
  );
  const stats = [];
  for (const track of tracks.rows) {
    const digs = await query<{ count: string }>(
      "SELECT count(*)::text AS count FROM crate_events WHERE track_id = $1 AND action = 'dig' AND undone = false",
      [track.id],
    );
    const skips = await query<{ count: string }>(
      "SELECT count(*)::text AS count FROM crate_events WHERE track_id = $1 AND action = 'skip' AND undone = false",
      [track.id],
    );
    const starts = await query<{ count: string }>(
      "SELECT count(*)::text AS count FROM listen_events WHERE track_id = $1",
      [track.id],
    );
    stats.push({
      trackID: track.id,
      title: track.title,
      digs: Number(digs.rows[0].count),
      skips: Number(skips.rows[0].count),
      starts: Number(starts.rows[0].count),
    });
  }
  return { follows: Number(follows.rows[0].count), tracks: stats };
});

app.post("/artist/invite", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const code = ((request.body as { code?: string }).code ?? "").trim().toUpperCase();
  const invite = await query<{ code: string; redeemed_by: string | null }>(
    "SELECT code, redeemed_by FROM artist_invites WHERE code = $1",
    [code],
  );
  if (!invite.rows[0] || invite.rows[0].redeemed_by) {
    return reply.code(400).send({ error: "That invite is not valid" });
  }
  await query("UPDATE artist_invites SET redeemed_by = $1 WHERE code = $2", [user.id, code]);
  await query("UPDATE users SET role = 'artist' WHERE id = $1 AND role = 'listener'", [user.id]);
  const artistId = await createArtistForUser(user.id, user.username);
  return { artistId, role: "artist" };
});

app.put("/artist/profile", async (request, reply) => {
  const user = await requireRole(request, reply, ["artist", "admin"]);
  if (!user) return;
  const body = request.body as { bio?: string; name?: string; city?: string; genres?: string[]; links?: string };
  const artist = await query<{ id: string }>("SELECT id FROM artists WHERE owner_user_id = $1", [user.id]);
  if (!artist.rows[0]) return reply.code(404).send({ error: "Artist profile missing" });
  await query(
    `UPDATE artists SET
      bio = COALESCE($2, bio),
      name = COALESCE($3, name),
      city = COALESCE($4, city),
      genres = COALESCE($5, genres),
      links = COALESCE($6, links)
     WHERE id = $1`,
    [artist.rows[0].id, body.bio ?? null, body.name ?? null, body.city ?? null, body.genres ?? null, body.links ?? null],
  );
  return { ok: true };
});

app.post("/artist/photo", async (request, reply) => {
  const user = await requireRole(request, reply, ["artist", "admin"]);
  if (!user) return;
  const artist = await query<{ id: string }>("SELECT id FROM artists WHERE owner_user_id = $1", [user.id]);
  if (!artist.rows[0]) return reply.code(404).send({ error: "Artist profile missing" });
  const file = await request.file();
  if (!file) return reply.code(400).send({ error: "Photo required" });
  const bytes = await file.toBuffer();
  const key = `artists/${artist.rows[0].id}/${crypto.randomUUID()}.jpg`;
  await media.put(key, bytes, file.mimetype || "image/jpeg");
  await query("UPDATE artists SET artwork_key = $2 WHERE id = $1", [artist.rows[0].id, key]);
  return { ok: true, artworkURL: signMediaURL(key) };
});

app.post("/submissions", async (request, reply) => {
  const user = await requireRole(request, reply, ["artist", "admin"]);
  if (!user) return;
  const artist = await query<{ id: string }>("SELECT id FROM artists WHERE owner_user_id = $1", [user.id]);
  if (!artist.rows[0] && user.role !== "admin") return reply.code(400).send({ error: "Artist profile missing" });
  const parts = request.parts();
  const fields: Record<string, string> = {};
  let clip: { bytes: Buffer; type: string } | null = null;
  let cover: { bytes: Buffer; type: string } | null = null;
  let photo: { bytes: Buffer; type: string } | null = null;
  for await (const part of parts) {
    if (part.type === "file") {
      const bytes = await part.toBuffer();
      if (part.fieldname === "clip") clip = { bytes, type: part.mimetype || "audio/mp4" };
      if (part.fieldname === "cover") cover = { bytes, type: part.mimetype || "image/jpeg" };
      if (part.fieldname === "profilePhoto") photo = { bytes, type: part.mimetype || "image/jpeg" };
    } else {
      fields[part.fieldname] = String(part.value ?? "");
    }
  }
  if (!clip) return reply.code(400).send({ error: "A 30-second clip is required" });
  if (fields.rightsAttested !== "true") return reply.code(400).send({ error: "Rights attestation is required" });
  const id = crypto.randomUUID();
  const clipKey = `clips/${id}.m4a`;
  await media.put(clipKey, clip.bytes, clip.type);
  let coverKey: string | null = null;
  let photoKey: string | null = null;
  if (cover) {
    coverKey = `covers/${id}.jpg`;
    await media.put(coverKey, cover.bytes, cover.type);
  }
  if (photo) {
    photoKey = `profiles/${artist.rows[0]?.id ?? user.id}.jpg`;
    await media.put(photoKey, photo.bytes, photo.type);
    if (artist.rows[0]) {
      await query("UPDATE artists SET artwork_key = $2, bio = COALESCE(NULLIF($3, ''), bio) WHERE id = $1", [
        artist.rows[0].id,
        photoKey,
        fields.bio ?? "",
      ]);
    }
  } else if (fields.bio && artist.rows[0]) {
    await query("UPDATE artists SET bio = $2 WHERE id = $1", [artist.rows[0].id, fields.bio]);
  }
  await query(
    `INSERT INTO submissions (
      id, artist_user_id, artist_id, title, primary_genre, secondary_genre, descriptors, explicit, unreleased,
      planned_release_date, bio, rights_attested, contributors, sample_disclosure, clip_key, cover_key,
      profile_photo_key, excerpt_start_seconds, status
    ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,true,$12,$13,$14,$15,$16,$17,'pending')`,
    [
      id,
      user.id,
      artist.rows[0]?.id ?? fields.artistId,
      fields.title ?? "Untitled",
      fields.primaryGenre ?? "rap",
      fields.secondaryGenre || null,
      (fields.descriptors ?? "").split(",").map((item) => item.trim()).filter(Boolean),
      fields.explicit === "true",
      fields.unreleased !== "false",
      fields.plannedReleaseDate || null,
      fields.bio ?? "",
      fields.contributors ?? "",
      fields.sampleDisclosure ?? "",
      clipKey,
      coverKey,
      photoKey,
      Number(fields.excerptStartSeconds ?? 0),
    ],
  );
  return { id, status: "pending" };
});

app.get("/submissions", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const rows = user.role === "admin" || user.role === "reviewer"
    ? await query("SELECT * FROM submissions ORDER BY created_at DESC")
    : await query("SELECT * FROM submissions WHERE artist_user_id = $1 ORDER BY created_at DESC", [user.id]);
  return { submissions: rows.rows.map(mapSubmission) };
});

app.post("/submissions/:id/withdraw", async (request, reply) => {
  const user = await requireUser(request, reply);
  if (!user) return;
  const id = (request.params as { id: string }).id;
  const deleted = await deleteSubmissionData(id, user.id, user.role === "admin");
  if (!deleted) {
    return reply.code(404).send({ error: "Submission not found" });
  }
  return { ok: true };
});

app.get("/media/:key", async (request, reply) => {
  const raw = decodeURIComponent((request.params as { key: string }).key);
  const querystring = request.query as { expires?: string; sig?: string };
  if (!querystring.expires || !querystring.sig || !verifyMediaSignature(raw, querystring.expires, querystring.sig)) {
    return reply.code(403).send({ error: "Signed URL expired or invalid" });
  }
  const stored = await media.get(raw);
  if (!stored) return reply.code(404).send({ error: "Not found" });
  const range = request.headers.range;
  if (range) {
    const match = /^bytes=(\d*)-(\d*)$/.exec(range);
    const total = stored.bytes.byteLength;
    if (!match || (!match[1] && !match[2]) || total === 0) {
      return reply.code(416).header("Content-Range", `bytes */${total}`).send();
    }

    let start: number;
    let end: number;
    if (!match[1]) {
      const suffixLength = Number(match[2]);
      if (!Number.isSafeInteger(suffixLength) || suffixLength <= 0) {
        return reply.code(416).header("Content-Range", `bytes */${total}`).send();
      }
      start = Math.max(0, total - suffixLength);
      end = total - 1;
    } else {
      start = Number(match[1]);
      end = match[2] ? Number(match[2]) : total - 1;
    }

    if (!Number.isSafeInteger(start) || !Number.isSafeInteger(end) || start < 0 || end < start || start >= total) {
      return reply.code(416).header("Content-Range", `bytes */${total}`).send();
    }
    end = Math.min(end, total - 1);
    const bytes = stored.bytes.subarray(start, end + 1);
    return reply
      .code(206)
      .type(stored.contentType)
      .header("Accept-Ranges", "bytes")
      .header("Content-Range", `bytes ${start}-${end}/${total}`)
      .header("Content-Length", String(bytes.byteLength))
      .header("Cache-Control", "private, max-age=60")
      .send(bytes);
  }
  return reply
    .type(stored.contentType)
    .header("Accept-Ranges", "bytes")
    .header("Cache-Control", "private, max-age=60")
    .send(stored.bytes);
});

app.get("/admin/dashboard", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin"]);
  if (!user) return;
  const signups = await query<{ count: string }>("SELECT count(*)::text AS count FROM users WHERE demo = false");
  const diggers = await query<{ count: string }>(
    "SELECT count(DISTINCT user_id)::text AS count FROM dig_days WHERE day = CURRENT_DATE",
  );
  const digs = await query<{ count: string }>(
    "SELECT count(*)::text AS count FROM crate_events WHERE action = 'dig' AND undone = false",
  );
  const follows = await query<{ count: string }>("SELECT count(*)::text AS count FROM follows");
  const revisits = await query<{ count: string }>(
    `SELECT count(*)::text AS count FROM saved_records
     WHERE last_revisited_at IS NOT NULL AND last_revisited_at > saved_at
       AND last_revisited_at <= saved_at + interval '7 days'`,
  );
  return {
    signups: Number(signups.rows[0].count),
    dailyActiveDiggers: Number(diggers.rows[0].count),
    digs: Number(digs.rows[0].count),
    follows: Number(follows.rows[0].count),
    revisits7d: Number(revisits.rows[0].count),
  };
});

app.get("/admin/users", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin"]);
  if (!user) return;
  const q = ((request.query as { q?: string }).q ?? "").trim();
  const rows = q
    ? await query(
        `SELECT id, email, username, role, banned, demo, created_at FROM users
         WHERE email ILIKE $1 OR username ILIKE $1 ORDER BY created_at DESC LIMIT 50`,
        [`%${q}%`],
      )
    : await query("SELECT id, email, username, role, banned, demo, created_at FROM users ORDER BY created_at DESC LIMIT 50");
  return { users: rows.rows };
});

app.delete("/admin/users/:id", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin"]);
  if (!user) return;
  const id = (request.params as { id: string }).id;
  if (id === user.id) {
    return reply.code(409).send({ error: "You can't delete the admin account you're using." });
  }
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(id)) {
    return reply.code(400).send({ error: "Invalid account id" });
  }
  const result = await deleteAccountData(id, user.id);
  if (result === "not-found") return reply.code(404).send({ error: "Account not found" });
  if (result === "last-admin") {
    return reply.code(409).send({ error: "The last administrator account can't be deleted." });
  }
  if (result === "self-delete") {
    return reply.code(409).send({ error: "You can't delete the admin account you're using." });
  }
  return { ok: true };
});

app.post("/admin/users/:id/ban", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin"]);
  if (!user) return;
  const banned = Boolean((request.body as { banned?: boolean }).banned);
  await query("UPDATE users SET banned = $2 WHERE id = $1", [(request.params as { id: string }).id, banned]);
  return { ok: true };
});

app.post("/admin/users/:id/role", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin"]);
  if (!user) return;
  const role = (request.body as { role?: Role }).role;
  if (!role || !["listener", "artist", "reviewer", "admin"].includes(role)) {
    return reply.code(400).send({ error: "Invalid role" });
  }
  const id = (request.params as { id: string }).id;
  await query("UPDATE users SET role = $2 WHERE id = $1", [id, role]);
  if (role === "artist") {
    const target = await query<{ username: string }>("SELECT username FROM users WHERE id = $1", [id]);
    const artistId = slug(target.rows[0]?.username ?? id);
    await query(
      `INSERT INTO artists (id, name, city, bio, genres, weekly_listeners, verified, owner_user_id)
       VALUES ($1, $2, '', '', '{}', 0, true, $3)
       ON CONFLICT (id) DO UPDATE SET owner_user_id = EXCLUDED.owner_user_id`,
      [artistId, target.rows[0]?.username ?? artistId, id],
    );
  }
  return { ok: true };
});

app.post("/admin/invites", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin"]);
  if (!user) return;
  const code = `UNDUG-${crypto.randomBytes(3).toString("hex").toUpperCase()}`;
  await query("INSERT INTO artist_invites (code, created_by) VALUES ($1, $2)", [code, user.id]);
  return { code };
});

app.get("/admin/submissions", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin", "reviewer"]);
  if (!user) return;
  const rows = await query(
    `SELECT s.*, a.name AS artist_name, a.city AS artist_city, a.bio AS artist_bio,
            a.genres AS artist_genres, a.weekly_listeners AS artist_weekly_listeners,
            a.verified AS artist_verified, a.artwork_key AS artist_artwork_key, a.links AS artist_links
     FROM submissions s LEFT JOIN artists a ON a.id = s.artist_id
     WHERE s.status = 'pending' ORDER BY s.created_at ASC`,
  );
  return {
    submissions: rows.rows.map((row) => ({
      ...mapSubmission(row),
      clipURL: signMediaURL(row.clip_key, 3600),
      artworkURL: row.cover_key ? signMediaURL(row.cover_key, 3600) : null,
      artistProfile: row.artist_name ? {
        id: row.artist_id,
        name: row.artist_name,
        city: row.artist_city ?? "",
        bio: row.artist_bio ?? "",
        genres: row.artist_genres ?? [],
        weeklyListeners: row.artist_weekly_listeners ?? 0,
        verified: row.artist_verified ?? false,
        artwork: row.artist_artwork_key ? String(row.artist_artwork_key).split("/").pop() : "",
        artworkURL: row.artist_artwork_key ? signMediaURL(row.artist_artwork_key, 3600) : null,
        links: row.artist_links ?? "",
      } : null,
    })),
  };
});

app.post("/admin/submissions/:id/approve", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin", "reviewer"]);
  if (!user) return;
  const id = (request.params as { id: string }).id;
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const found = await client.query("SELECT * FROM submissions WHERE id = $1 FOR UPDATE", [id]);
    const row = found.rows[0];
    if (!row) {
      await client.query("ROLLBACK");
      return reply.code(404).send({ error: "Not found" });
    }
    await client.query("UPDATE submissions SET status = 'approved', reviewer_note = $2 WHERE id = $1", [
      id,
      (request.body as { note?: string }).note ?? null,
    ]);
    await client.query(
      `INSERT INTO tracks (
        id, artist_id, title, primary_genre, secondary_genre, descriptors, explicit, unreleased,
        planned_release_date, clip_key, duration_seconds, status, territories, cover_key, excerpt_start_seconds, demo
      ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,30,'approved','{US,CA,GB,AU}',$11,$12,false)
      ON CONFLICT (id) DO UPDATE SET status = 'approved', title = EXCLUDED.title`,
      [
        id,
        row.artist_id,
        row.title,
        row.primary_genre,
        row.secondary_genre,
        row.descriptors,
        row.explicit,
        row.unreleased,
        row.planned_release_date,
        row.clip_key,
        row.cover_key,
        row.excerpt_start_seconds,
      ],
    );
    await client.query("COMMIT");
    return { ok: true };
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
});

app.post("/admin/submissions/:id/reject", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin", "reviewer"]);
  if (!user) return;
  const note = (request.body as { reason?: string }).reason ?? "";
  if (!note.trim()) return reply.code(400).send({ error: "A reason is required" });
  await query("UPDATE submissions SET status = 'rejected', reviewer_note = $2 WHERE id = $1", [
    (request.params as { id: string }).id,
    note,
  ]);
  return { ok: true };
});

app.get("/admin/reports", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin", "reviewer"]);
  if (!user) return;
  const rows = await query("SELECT * FROM reports ORDER BY created_at DESC");
  return { reports: rows.rows };
});

app.post("/admin/reports/:id/resolve", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin", "reviewer"]);
  if (!user) return;
  await query("UPDATE reports SET resolved = true WHERE id = $1", [(request.params as { id: string }).id]);
  return { ok: true };
});

app.post("/admin/tracks/:id/takedown", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin", "reviewer"]);
  if (!user) return;
  await query("UPDATE tracks SET status = 'takenDown' WHERE id = $1", [(request.params as { id: string }).id]);
  return { ok: true };
});

app.get("/admin/artists", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin"]);
  if (!user) return;
  const rows = await query("SELECT id, name, city, bio, genres, weekly_listeners, verified, demo FROM artists ORDER BY name");
  return { artists: rows.rows };
});

app.get("/admin/artists/:id", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin", "reviewer"]);
  if (!user) return;
  const id = (request.params as { id: string }).id;
  const result = await query("SELECT * FROM artists WHERE id = $1", [id]);
  const row = result.rows[0];
  if (!row) return reply.code(404).send({ error: "Artist profile not found" });
  return {
    artist: {
      id: row.id,
      name: row.name,
      city: row.city,
      bio: row.bio,
      genres: row.genres ?? [],
      weeklyListeners: row.weekly_listeners ?? 0,
      verified: row.verified ?? false,
      artwork: row.artwork_key ? String(row.artwork_key).split("/").pop() : "",
      artworkURL: row.artwork_key ? signMediaURL(row.artwork_key, 3600) : null,
      links: row.links ?? "",
    },
  };
});

app.get("/admin/tracks", async (request, reply) => {
  const user = await requireRole(request, reply, ["admin"]);
  if (!user) return;
  const rows = await query(
    "SELECT id, artist_id, title, primary_genre, status, demo, planned_release_date FROM tracks ORDER BY created_at DESC",
  );
  return { tracks: rows.rows };
});

app.get("/legal/privacy", async (_request, reply) => {
  return reply.type("text/markdown").send(privacyPolicy);
});

app.get("/legal/terms", async (_request, reply) => {
  return reply.type("text/markdown").send(termsOfUse);
});

function publicUser(user: AuthUser) {
  return { id: user.id, email: user.email, username: user.username, role: user.role };
}

async function createArtistForUser(userId: string, username: string) {
  const artistId = slug(username);
  await query(
    `INSERT INTO artists (id, name, city, bio, genres, weekly_listeners, verified, owner_user_id)
     VALUES ($1, $2, '', '', '{}', 0, true, $3)
     ON CONFLICT (id) DO UPDATE SET owner_user_id = EXCLUDED.owner_user_id`,
    [artistId, username, userId],
  );
  return artistId;
}

async function deleteSubmissionData(submissionId: string, actingUserId: string, isAdmin: boolean): Promise<boolean> {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const result = await client.query<{
      artist_user_id: string;
      clip_key: string;
      cover_key: string | null;
    }>("SELECT artist_user_id, clip_key, cover_key FROM submissions WHERE id = $1 FOR UPDATE", [submissionId]);
    const submission = result.rows[0];
    if (!submission || (submission.artist_user_id !== actingUserId && !isAdmin)) {
      await client.query("ROLLBACK");
      return false;
    }

    await deleteTrackRecords(client, [submissionId]);
    await client.query("DELETE FROM submissions WHERE id = $1", [submissionId]);
    await deleteUnreferencedMedia(client, [submission.clip_key, submission.cover_key]);
    await client.query("COMMIT");
    return true;
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}

async function deleteTrackRecords(client: import("pg").PoolClient, trackIDs: string[]) {
  const ids = [...new Set(trackIDs)];
  if (!ids.length) return;

  await client.query("DELETE FROM heard_tracks WHERE track_id = ANY($1::text[])", [ids]);
  await client.query("DELETE FROM crate_events WHERE track_id = ANY($1::text[])", [ids]);
  await client.query(
    `WITH cleaned AS (
       SELECT crate.user_id, crate.day,
              ARRAY(
                SELECT item.track_id
                FROM unnest(crate.track_ids) WITH ORDINALITY AS item(track_id, position)
                WHERE NOT (item.track_id = ANY($1::text[]))
                ORDER BY item.position
              ) AS track_ids,
              GREATEST(0, crate.current_index - (
                SELECT count(*)::integer
                FROM unnest(crate.track_ids) WITH ORDINALITY AS item(track_id, position)
                WHERE item.track_id = ANY($1::text[])
                  AND item.position <= crate.current_index
              )) AS current_index
       FROM daily_crates AS crate
       WHERE crate.track_ids && $1::text[]
     )
     UPDATE daily_crates AS crate
     SET track_ids = cleaned.track_ids,
         current_index = LEAST(cleaned.current_index, cardinality(cleaned.track_ids))
     FROM cleaned
     WHERE crate.user_id = cleaned.user_id AND crate.day = cleaned.day`,
    [ids],
  );
  await client.query(
    `UPDATE crate_history AS history
     SET track_ids = ARRAY(
       SELECT item.track_id
       FROM unnest(history.track_ids) WITH ORDINALITY AS item(track_id, position)
       WHERE NOT (item.track_id = ANY($1::text[]))
       ORDER BY item.position
     )
     WHERE history.track_ids && $1::text[]`,
    [ids],
  );
  await client.query("DELETE FROM tracks WHERE id = ANY($1::text[])", [ids]);
}

async function deleteUnreferencedMedia(client: import("pg").PoolClient, mediaKeys: Array<string | null>) {
  const keys = [...new Set(mediaKeys.filter((key): key is string => Boolean(key)))];
  if (!keys.length) return;
  await client.query(
    `DELETE FROM media_objects AS media
     WHERE media.key = ANY($1::text[])
       AND NOT EXISTS (SELECT 1 FROM tracks WHERE clip_key = media.key OR cover_key = media.key)
       AND NOT EXISTS (
         SELECT 1 FROM submissions
         WHERE clip_key = media.key OR cover_key = media.key OR profile_photo_key = media.key
       )
       AND NOT EXISTS (SELECT 1 FROM artists WHERE artwork_key = media.key)
       AND NOT EXISTS (SELECT 1 FROM profiles WHERE photo_key = media.key)`,
    [keys],
  );
}

async function deleteAccountData(
  userId: string,
  actingAdminId?: string,
): Promise<"not-found" | "last-admin" | "self-delete" | null> {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    // Serialize account deletes so concurrent admin removals can't both pass
    // the last-admin check using stale counts.
    await client.query("SELECT pg_advisory_xact_lock(hashtext($1))", ["undug.account-deletion"]);
    if (actingAdminId === userId) {
      await client.query("ROLLBACK");
      return "self-delete";
    }
    const target = await client.query<{ role: string }>("SELECT role FROM users WHERE id = $1 FOR UPDATE", [userId]);
    if (!target.rows[0]) {
      await client.query("ROLLBACK");
      return "not-found";
    }
    if (target.rows[0].role === "admin") {
      const admins = await client.query<{ id: string }>("SELECT id FROM users WHERE role = 'admin' FOR UPDATE");
      if (admins.rows.length <= 1) {
        await client.query("ROLLBACK");
        return "last-admin";
      }
    }

    const artists = await client.query<{ id: string; artwork_key: string | null }>(
      "SELECT id, artwork_key FROM artists WHERE owner_user_id = $1",
      [userId],
    );
    const artistIDs = artists.rows.map((row) => row.id);
    const submissions = await client.query<{ clip_key: string; cover_key: string | null; profile_photo_key: string | null }>(
      "SELECT clip_key, cover_key, profile_photo_key FROM submissions WHERE artist_user_id = $1",
      [userId],
    );
    const tracks = artistIDs.length
      ? await client.query<{ id: string; clip_key: string; cover_key: string | null }>(
          "SELECT id, clip_key, cover_key FROM tracks WHERE artist_id = ANY($1::text[])",
          [artistIDs],
        )
      : { rows: [] as { id: string; clip_key: string; cover_key: string | null }[] };
    const profile = await client.query<{ photo_key: string | null }>("SELECT photo_key FROM profiles WHERE user_id = $1", [userId]);
    const keys = new Set<string>();
    for (const row of artists.rows) if (row.artwork_key) keys.add(row.artwork_key);
    for (const row of submissions.rows) {
      keys.add(row.clip_key);
      if (row.cover_key) keys.add(row.cover_key);
      if (row.profile_photo_key) keys.add(row.profile_photo_key);
    }
    for (const row of tracks.rows) {
      keys.add(row.clip_key);
      if (row.cover_key) keys.add(row.cover_key);
    }
    if (profile.rows[0]?.photo_key) keys.add(profile.rows[0].photo_key);
    await deleteTrackRecords(client, tracks.rows.map((row) => row.id));
    await client.query("DELETE FROM submissions WHERE artist_user_id = $1", [userId]);
    if (artistIDs.length) {
      await client.query("DELETE FROM artists WHERE id = ANY($1::text[])", [artistIDs]);
    }
    await client.query("DELETE FROM users WHERE id = $1", [userId]);
    await deleteUnreferencedMedia(client, Array.from(keys));
    await client.query("COMMIT");
    return null;
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}

async function userFromRequestSafe(request: Parameters<typeof userFromRequest>[0]) {
  return userFromRequest(request);
}

async function zoneFor(userId: string, request: { headers: Record<string, unknown>; query?: unknown }) {
  const zone = timeZoneFromRequest(request.headers, request.query as Record<string, unknown> | undefined);
  await rememberTimeZone(userId, zone);
  return zone;
}

function sendCrateError(reply: { code: (status: number) => { send: (body: unknown) => unknown } }, error: unknown) {
  if (error instanceof CrateError) return reply.code(error.status).send({ error: error.message });
  throw error;
}

async function loadProfile(userId: string) {
  const result = await query<{
    favorite_genres: string[];
    favorite_artist_ids: string[];
    personalization: boolean;
    onboarding_complete: boolean;
    notifications_enabled: boolean;
    display_name: string;
    bio: string;
    photo_key: string | null;
    timezone: string;
    artist_view: boolean;
  }>("SELECT * FROM profiles WHERE user_id = $1", [userId]);
  const row = result.rows[0];
  return {
    favoriteGenres: row?.favorite_genres ?? [],
    favoriteArtistIds: row?.favorite_artist_ids ?? [],
    personalization: row?.personalization ?? true,
    onboardingComplete: row?.onboarding_complete ?? false,
    notificationsEnabled: row?.notifications_enabled ?? false,
    displayName: row?.display_name ?? "",
    bio: row?.bio ?? "",
    photoKey: row?.photo_key ?? null,
    photoURL: row?.photo_key ? signMediaURL(row.photo_key) : null,
    timezone: row?.timezone ?? "UTC",
    artistView: row?.artist_view ?? false,
  };
}

async function accountSnapshot(user: AuthUser, request: { headers: Record<string, unknown>; query?: unknown }) {
  const timeZone = await zoneFor(user.id, request);
  const profile = await loadProfile(user.id);
  const artist = await query("SELECT id FROM artists WHERE owner_user_id = $1", [user.id]);
  const crate = profile.onboardingComplete ? await ensureCrate(user.id, timeZone) : null;
  const saved = await query<{ track_id: string; saved_at: Date; last_revisited_at: Date | null }>(
    "SELECT track_id, saved_at, last_revisited_at FROM saved_records WHERE user_id = $1 ORDER BY saved_at DESC",
    [user.id],
  );
  const follows = await query<{ artist_id: string }>("SELECT artist_id FROM follows WHERE user_id = $1", [user.id]);
  const blocks = await query<{ artist_id: string }>("SELECT artist_id FROM blocks WHERE user_id = $1", [user.id]);
  return {
    user: publicUser(user),
    profile,
    artistId: artist.rows[0]?.id ?? null,
    crate,
    saved: saved.rows.map((row) => ({
      trackID: row.track_id,
      savedAt: row.saved_at,
      lastRevisitedAt: row.last_revisited_at,
    })),
    follows: follows.rows.map((row) => row.artist_id),
    blocks: blocks.rows.map((row) => row.artist_id),
    history: await crateHistory(user.id),
    streak: await diggingStreak(user.id, timeZone),
  };
}

async function loadCatalog(userId: string) {
  const blocked = await query<{ artist_id: string }>("SELECT artist_id FROM blocks WHERE user_id = $1", [userId]);
  const blockedIDs = new Set(blocked.rows.map((row) => row.artist_id));
  const artists = await query("SELECT * FROM artists ORDER BY name");
  const tracks = await query("SELECT * FROM tracks WHERE status = 'approved' ORDER BY title");
  return {
    artists: artists.rows
      .filter((row) => !blockedIDs.has(row.id))
      .map((row) => ({
        id: row.id,
        name: row.name,
        city: row.city,
        bio: row.bio,
        genres: row.genres,
        weeklyListeners: row.weekly_listeners,
        verified: row.verified,
        artwork: row.artwork_key ?? "",
        artworkURL: row.artwork_key ? signMediaURL(row.artwork_key) : null,
        links: row.links ?? "",
        demo: row.demo,
      })),
    tracks: tracks.rows
      .filter((row) => !blockedIDs.has(row.artist_id))
      .map((row) => ({
        id: row.id,
        artistId: row.artist_id,
        title: row.title,
        primaryGenre: row.primary_genre,
        secondaryGenre: row.secondary_genre,
        descriptors: row.descriptors,
        explicit: row.explicit,
        unreleased: row.unreleased,
        plannedReleaseDate: row.planned_release_date,
        releaseURL: row.release_url,
        clip: row.clip_key,
        clipURL: signMediaURL(row.clip_key),
        durationSeconds: row.duration_seconds,
        status: row.status,
        territories: row.territories,
        coverArt: row.cover_key,
        coverURL: row.cover_key ? signMediaURL(row.cover_key) : null,
        excerptStartSeconds: row.excerpt_start_seconds,
        demo: row.demo,
      })),
  };
}

function mapSubmission(row: Record<string, unknown>) {
  return {
    id: row.id,
    artistID: row.artist_id,
    title: row.title,
    primaryGenre: row.primary_genre,
    secondaryGenre: row.secondary_genre,
    descriptors: row.descriptors,
    explicit: row.explicit,
    unreleased: row.unreleased,
    plannedReleaseDate: row.planned_release_date,
    bio: row.bio,
    rightsAttested: row.rights_attested,
    contributors: row.contributors,
    sampleDisclosure: row.sample_disclosure,
    clipFileName: row.clip_key,
    artworkFileName: row.cover_key ?? "",
    profilePhotoFileName: row.profile_photo_key ?? "",
    excerptStartSeconds: row.excerpt_start_seconds,
    status: row.status,
    reviewerNote: row.reviewer_note,
    createdAt: row.created_at,
  };
}

function slug(value: string) {
  return value.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || crypto.randomUUID();
}

const privacyPolicy = `# DRAFT Privacy Policy

This draft is for lawyer review and is not a final policy.

undug is an 18+ music discovery app. We collect the email, username, and password you use to create an account, your taste choices, follows, digs, skips, and listening events such as clip starts and active play time. We store this in PostgreSQL hosted on Render so the daily crate, Dug library, and moderation can work.

We do not sell personal data. We use the data to run the service, keep accounts secure, moderate user-submitted music, and understand whether people return to dig.

Artists may upload a 30-second clip, cover art, profile photo, and bio. Full songs are not uploaded. You can delete your account in the app. Deletion removes your account and associated listening records from our database.

Contact: legal@undug.app
`;

const termsOfUse = `# DRAFT Terms of Use

This draft is for lawyer review and is not a final policy.

undug is for people 18 or older. By creating an account you confirm your age and agree to these terms and the privacy policy.

You may dig, skip, follow, and save tracks. Artists may submit clips only if they attest that they hold the rights to the recording, artwork, and metadata. We may remove content after a report, a rights complaint, or a DMCA-style takedown request.

You can report or block an artist. Do not upload unlawful, infringing, or intimate imagery.

Contact: legal@undug.app
`;

export { app };

if (process.env.UNDUG_NO_LISTEN !== "1") {
  await app.listen({ port, host: "0.0.0.0" });
  if (process.env.UNDUG_SEED_DEMO_ON_START === "1") {
    const { seedDemoCatalog } = await import("./seed.js");
    void seedDemoCatalog()
      .then((refreshedCrates) => {
        app.log.info({ refreshedCrates }, "Demo catalog seed completed");
      })
      .catch((error) => {
        app.log.error({ err: error }, "Demo catalog seed failed");
      });
  }
}
