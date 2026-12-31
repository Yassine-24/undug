import {deleteTrackRecords,deleteUnreferencedMedia,detachTracks} from "./cleanup.js";
import "dotenv/config";
import sharp from "sharp";
import { parseBuffer } from "music-metadata";
import { registerCodes, withCode } from "./codes.js";
import crypto from "node:crypto";
import Fastify from "fastify";
import cors from "@fastify/cors";
import multipart from "@fastify/multipart";
import { pool, query } from "./db.js";
import {
  hashPassword,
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
  createExtras,
  listExtras,
  undoAction,
} from "./crate.js";
import { bumpTasteRevision } from "./picks.js";

const app = Fastify({ logger: process.env.UNDUG_NO_LISTEN !== "1", bodyLimit: 25 * 1024 * 1024 });
const media = createMediaStore();
const market = process.env.PILOT_MARKET ?? "US";
if(!/^[A-Z]{2}$/.test(market)) throw new Error("PILOT_MARKET must be a two-letter market");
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

registerCodes(app);
app.post("/auth/signup", async (request, reply) => {
  const body = request.body as {
    email?: string;
    username?: string;
    password?: string;
    code?: string; invite?: string;
    ageConfirmed?: boolean;
    role?: string;
  };
  const email = body.email?.trim().toLowerCase() ?? "";
  const username = body.username?.trim() ?? "";
  const password = body.password ?? "";
  const role: Role = body.role === "artist" ? "artist" : "listener";
  if (body.ageConfirmed !== true) return reply.code(400).send({ error: "Confirm you are 18 or older" });
  if (!email.includes("@") || username.length < 2 || password.length < 8) {
    return reply.code(400).send({ error: "Email, username, and a password of at least 8 characters are required" });
  }
  const id = crypto.randomUUID();
  try {
    const ok = await withCode(email,"signup",body.code ?? "",async client => {
      await client.query("SELECT pg_advisory_xact_lock(hashtext(lower($1)))",[username]);
      const taken = await client.query("SELECT 1 FROM users WHERE lower(username)=lower($1)",[username]);
      if (taken.rowCount) throw Object.assign(new Error("Username taken"), {code:"23505"});
      await client.query("INSERT INTO users (id,email,username,password_hash,role,verified_at) VALUES ($1,$2,$3,$4,$5,now())",
        [id,email,username,await hashPassword(password),role]);
      await client.query("INSERT INTO profiles (user_id,onboarding_complete) VALUES ($1,false)",[id]);
      if (role === "artist") {
        const invite = await client.query("DELETE FROM artist_invites WHERE code=$1 AND redeemed_by IS NULL RETURNING code",[body.invite?.trim().toUpperCase() ?? ""]);
        if (!invite.rowCount) throw new Error("INVITE");
        await createArtistForUser(id,username,client);
      }
    });
    if (!ok) return reply.code(400).send({error:"Invalid or expired code."});
  } catch (error) {
    if ((error as Error).message === "INVITE") return reply.code(400).send({error:"A valid artist invitation is required."});
    if ((error as {code?:string}).code === "23505") return reply.code(409).send({error:"Email or username already used."});
    throw error;
  }
  const user = { id, email, username, role, banned: false };
  return { token: signToken(user), user: publicUser(user) };
});

app.post("/auth/login", async (request, reply) => {
  const body = request.body as { identifier?: string; email?: string; password?: string };
  const rawIdentifier = body?.identifier ?? body?.email;
  const identifier = typeof rawIdentifier === "string" ? rawIdentifier.trim() : "";
  if (!identifier || typeof body?.password !== "string") return reply.code(400).send({error:"Enter your username or email and password."});
  const result = await query<AuthUser & { password_hash: string; verified_at: Date | null }>(
    `SELECT id, email, username, role, banned, password_hash, session_version, verified_at
     FROM users WHERE lower(email) = lower($1) OR lower(username) = lower($1)
     ORDER BY (lower(email) = lower($1)) DESC LIMIT 2`,
    [identifier],
  );
  const row = result.rows[0];
  // Prefer a matching email. Legacy handles differing only by case must use email.
  if (!row || (result.rows.length > 1 && row.email.toLowerCase() !== identifier.toLowerCase())
      || !(await verifyPassword(body.password ?? "", row.password_hash))) {
    return reply.code(401).send({ error: "Username, email or password is incorrect" });
  }
  if (row.banned) return reply.code(403).send({ error: "This account is banned" });
  if (!row.verified_at && ["listener","artist"].includes(row.role)) return reply.code(403).send({error:"Verify your email using Forgot password to continue."});
  const user = { session_version:row.session_version, id: row.id, email: row.email, username: row.username, role: row.role, banned: row.banned };
  return { token: signToken(user), user: publicUser(user) };
});

app.post("/auth/reset", async (request,reply) => {
  const body=request.body as {email?:string;code?:string;password?:string};
  const email=body.email?.trim().toLowerCase() ?? "";
  const password=body.password ?? "";
  if(password.length<8) return reply.code(400).send({error:"Use at least eight characters."});
  const ok=await withCode(email,"reset",body.code ?? "",async client=>{
    await client.query("UPDATE users SET password_hash=$1, session_version=session_version+1,verified_at=now() WHERE email=$2",[await hashPassword(password),email]);
  });
  if(!ok) return reply.code(400).send({error:"Invalid or expired code."});
  return {ok:true};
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

async function square(bytes: Buffer) {
  return sharp(bytes, {limitInputPixels: 40000000}).rotate()
    .resize(1536,1536,{fit:"cover",withoutEnlargement:true}).jpeg({quality:84}).toBuffer();
}

async function swapPhoto(userId:string, artist:boolean, bytes:Buffer|null, background=false) {
  const client = await pool.connect();
  const key = bytes ? (artist ? "artists/" : "profiles/")+userId+"/"+crypto.randomUUID()+".jpg" : null;
  const table = artist ? "artists" : "profiles";
  const field = background ? "background_key" : artist ? "artwork_key" : "photo_key";
  const owner = artist ? "owner_user_id" : "user_id";
  try {
    await client.query("BEGIN");
    const old = await client.query("SELECT "+field+" AS key FROM "+table+" WHERE "+owner+"=$1 FOR UPDATE",[userId]);
    if(!old.rowCount) throw new Error("Profile missing");
    if (bytes && key) {
      if ((process.env.MEDIA_STORE ?? "postgres")==="postgres")
        await client.query("INSERT INTO media_objects (key,content_type,bytes) VALUES ($1,'image/jpeg',$2)",[key,bytes]);
      else await media.put(key,bytes,"image/jpeg");
    }
    await client.query("UPDATE "+table+" SET "+field+"=$2 WHERE "+owner+"=$1",[userId,key]);
    const prior = old.rows[0].key;
    if (artist && !background && prior) await client.query("UPDATE submissions SET profile_photo_key=NULL WHERE artist_user_id=$1 AND profile_photo_key=$2",[userId,prior]);
    await deleteUnreferencedMedia(client,[prior]);
    await client.query("COMMIT");
    return key;
  } catch(error) {
    await client.query("ROLLBACK");
    throw error;
  } finally { client.release(); }
}

for(const url of ["/profile/photo","/artist/photo","/artist/background"]) {
  const artist=url.startsWith("/artist/");
  app.route({method:["POST","DELETE"],url,handler:async (request,reply)=>{
    const user=artist ? await requireRole(request,reply,["artist","admin"]) : await requireUser(request,reply);
    if(!user) return;
    let bytes:Buffer|null=null;
    if(request.method==="POST") {
      const file=await request.file();
      if(!file) return reply.code(400).send({error:"Photo required"});
      try { bytes=await square(await file.toBuffer()); }
      catch {return reply.code(400).send({error:"Invalid photo"});}
    }
    const key=await swapPhoto(user.id,artist,bytes,url==="/artist/background");
    return artist ? {ok:true,artworkURL:key?signMediaURL(key):null} : {ok:true,profile:await loadProfile(user.id)};
  }});
}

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
  const count = body.count ?? 4;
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
  if(!Number.isFinite(body.activeSeconds) || (body.activeSeconds ?? 0)<10) return reply.code(400).send({error:"Listen for at least 10 seconds."});
  await query(
    "INSERT INTO listen_events (id, user_id, track_id, artist_id, active_seconds) SELECT $1,$2,id,artist_id,$5 FROM tracks WHERE id=$3 AND artist_id=$4 AND status='approved'",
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
  if (user.role !== "listener") return reply.code(409).send({error:"Only listeners can redeem an invitation."});
  const client=await pool.connect();
  try {
    await client.query("BEGIN");
    const changed=await client.query("UPDATE users SET role='artist' WHERE id=$1 AND role='listener' RETURNING id",[user.id]);
    const invite=await client.query("DELETE FROM artist_invites WHERE code=$1 AND redeemed_by IS NULL RETURNING code",[code]);
    if(!invite.rowCount || !changed.rowCount) {
      await client.query("ROLLBACK");
      return reply.code(400).send({error:"Invalid invitation."});
    }
    const artistId=await createArtistForUser(user.id,user.username,client);
    await client.query("COMMIT");
    return {artistId,role:"artist"};
  } catch(error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {client.release();}
});

function validLink(link:string) {
  try {
    const url=new URL(link);
    return url.protocol==="https:" && !url.username && !url.password;
  } catch {return false;}
}

app.put("/artist/profile", async (request, reply) => {
  const user = await requireRole(request, reply, ["artist", "admin"]);
  if (!user) return;
  const body = request.body as { bio?: string; name?: string; city?: string; genres?: string[]; links?: string };
  if (body.links && !validLink(body.links)) return reply.code(400).send({error:"Use a single HTTPS profile link."});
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
  const release = fields.releaseURL?.trim() || null;
  if (release && (fields.unreleased !== "false" || !validLink(release)))
    return reply.code(400).send({error:"Use an HTTPS link for a released track."});
  if (!fields.title?.trim() || !fields.primaryGenre?.trim()) return reply.code(400).send({error:"Title and genre required"});
  try {
    const {format}=await parseBuffer(clip.bytes,{mimeType:"audio/mp4"});
    if (!format.duration || Math.abs(format.duration-30)>0.5 || format.trackInfo?.length!==1 || format.trackInfo[0].codecId!=="mp4a")
      return reply.code(400).send({error:"Upload one 30-second AAC clip."});
    if (cover) cover={bytes:await square(cover.bytes),type:"image/jpeg"};
    if (photo) photo={bytes:await square(photo.bytes),type:"image/jpeg"};
  } catch {return reply.code(400).send({error:"Invalid audio or artwork."});}
  const id = crypto.randomUUID();
  const clipKey = `clips/${id}.m4a`;
  await media.put(clipKey, clip.bytes, "audio/mp4");
  let coverKey: string | null = null;
  const photoKey = null;
  if (cover) {
    coverKey = `covers/${id}.jpg`;
    await media.put(coverKey, cover.bytes, cover.type);
  }
  if (photo) await swapPhoto(user.id,true,photo.bytes);
  await query(
    `INSERT INTO submissions (
      id, artist_user_id, artist_id, title, primary_genre, secondary_genre, descriptors, explicit, unreleased,
      planned_release_date, bio, rights_attested, contributors, sample_disclosure, clip_key, cover_key,
      profile_photo_key, excerpt_start_seconds, release_url, status
    ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,true,$12,$13,$14,$15,$16,$17,$18,'pending')`,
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
      0, release,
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
  const unavailable=await query("SELECT 1 FROM tracks WHERE (clip_key=$1 OR cover_key=$1) AND (status <> 'approved' OR NOT ($2=ANY(territories))) LIMIT 1",[raw,market]);
  if(unavailable.rowCount) return reply.code(404).send({error:"Not found"});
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
    const existing=await query("SELECT id FROM artists WHERE owner_user_id=$1",[id]);
    if (target.rows[0] && !existing.rowCount) await createArtistForUser(id,target.rows[0].username);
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
            a.verified AS artist_verified, a.artwork_key AS artist_artwork_key, a.background_key AS artist_background_key, a.links AS artist_links
     FROM submissions s LEFT JOIN artists a ON a.id = s.artist_id
     WHERE s.status = 'pending' ORDER BY s.created_at ASC`,
  );
  return {
    submissions: rows.rows.map((row) => ({
      ...mapSubmission(row),
      clipURL: signMediaURL(row.clip_key, 3600),
      artworkURL: row.cover_key ? signMediaURL(row.cover_key, 3600) : row.artist_artwork_key ? signMediaURL(row.artist_artwork_key,3600) : null,
      artistProfile: row.artist_name ? {
        id: row.artist_id,
        name: row.artist_name,
        city: row.artist_city ?? "",
        bio: row.artist_bio ?? "",
        genres: row.artist_genres ?? [],
        weeklyListeners: row.artist_weekly_listeners ?? 0,
        verified: row.artist_verified ?? false,
        backgroundURL: row.artist_background_key ? signMediaURL(row.artist_background_key,3600) : null,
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
    if(row.status !== "pending" || !row.rights_attested) {
      await client.query("ROLLBACK");
      return reply.code(409).send({error:"Submission is no longer eligible for approval."});
    }
    await client.query("UPDATE submissions SET status = 'approved', reviewer_note = $2 WHERE id = $1", [
      id,
      (request.body as { note?: string }).note ?? null,
    ]);
    await client.query(
      `INSERT INTO tracks (
        id, artist_id, title, primary_genre, secondary_genre, descriptors, explicit, unreleased,
        planned_release_date, clip_key, duration_seconds, status, territories, cover_key, excerpt_start_seconds, release_url, demo
      ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,30,'approved',ARRAY[$14::text],$11,$12,$13,false)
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
        row.release_url,
        market,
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
  const rejected = await query("UPDATE submissions SET status = 'rejected', reviewer_note = $2 WHERE id = $1 AND status = 'pending'", [
    (request.params as { id: string }).id,
    note,
  ]);
  if (!rejected.rowCount) return reply.code(409).send({error:"Submission no longer pending."});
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
  const id=(request.params as {id:string}).id;
  const client=await pool.connect();
  try {
    await client.query("BEGIN");
    await client.query("UPDATE tracks SET status='takenDown' WHERE id=$1",[id]);
    await detachTracks(client,[id]);
    await client.query("COMMIT");
  } catch(error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {client.release();}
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

async function createArtistForUser(userId: string, username: string, db: Pick<typeof pool,"query"> = pool) {
  const artistId = crypto.randomUUID();
  await db.query(
    `INSERT INTO artists (id, name, city, bio, genres, weekly_listeners, verified, owner_user_id)
     VALUES ($1, $2, '', '', '{}', 0, true, $3)`,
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

    const artists = await client.query<{ id: string; artwork_key: string | null; background_key:string|null }>(
      "SELECT id, artwork_key, background_key FROM artists WHERE owner_user_id = $1",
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
    for (const row of artists.rows) if (row.background_key) keys.add(row.background_key);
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
  const pinned=await query("UPDATE profiles SET pilot_timezone=COALESCE(pilot_timezone,$2) WHERE user_id=$1 RETURNING pilot_timezone",[userId,zone]);
  return pinned.rows[0]?.pilot_timezone ?? zone;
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
    extras: crate ? await listExtras(user.id,timeZone) : [],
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
  const artists = await query(`SELECT a.*, COALESCE(stats.listeners,0) AS measured
    FROM artists a LEFT JOIN (
      SELECT artist_id,count(DISTINCT user_id)::int AS listeners FROM listen_events
      WHERE started_at>now()-interval '7 days' AND active_seconds>=10 GROUP BY artist_id
    ) stats ON stats.artist_id=a.id ORDER BY a.name`);
  const tracks = await query("SELECT * FROM tracks WHERE status = 'approved' AND $1=ANY(territories) ORDER BY title",[market]);
  return {
    artists: artists.rows
      .filter((row) => !blockedIDs.has(row.id))
      .map((row) => ({
        id: row.id,
        name: row.name,
        city: row.city,
        bio: row.bio,
        genres: row.genres,
        weeklyListeners: row.demo ? row.weekly_listeners : row.measured,
        verified: row.verified,
        backgroundURL: row.background_key ? signMediaURL(row.background_key) : null,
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
    releaseURL: row.release_url,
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
    createdAt: row.created_at instanceof Date ? row.created_at.toISOString().replace(/\.\d{3}Z$/, "Z") : row.created_at,
  };
}

function slug(value: string) {
  return value.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || crypto.randomUUID();
}

const privacyPolicy = `# DRAFT Privacy Policy

This draft is for lawyer review and is not a final policy.

undug is an 18+ music discovery app. We use Resend to send verification and recovery codes to your email. We store password hashes, short-lived code digests, your email, username, your taste choices, follows, digs, skips, and listening events such as clip starts and active play time. We store this in PostgreSQL hosted on Render so the daily crate, Dug library, and moderation can work.

We do not sell personal data. We use the data to run the service, keep accounts secure, moderate user-submitted music, and understand whether people return to dig.

Artists may upload a 30-second clip, cover art, profile photo, background, city, profile link, and bio. Full songs are not uploaded. You can delete your account in the app. Deletion removes your account and associated listening records from our database.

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
