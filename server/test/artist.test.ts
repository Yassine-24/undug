import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import crypto from "node:crypto";
import { pool, query } from "../src/db.js";

process.env.UNDUG_NO_LISTEN = "1";
process.env.JWT_SECRET ??= "test-jwt-secret";
process.env.MEDIA_SIGNING_SECRET ??= "test-media-secret";
process.env.MEDIA_STORE ??= "postgres";

const { app } = await import("../src/index.js");

type Auth = { token: string; user: { id: string; role: string; username: string } };

async function migrate() {
  const fs = await import("node:fs");
  const path = await import("node:path");
  const dir = path.resolve("migrations");
  await pool.query(`CREATE TABLE IF NOT EXISTS schema_migrations (
    id TEXT PRIMARY KEY,
    applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
  )`);
  for (const file of fs.readdirSync(dir).filter((name) => name.endsWith(".sql")).sort()) {
    const applied = await pool.query("SELECT 1 FROM schema_migrations WHERE id = $1", [file]);
    if (applied.rowCount) continue;
    await pool.query(fs.readFileSync(path.join(dir, file), "utf8"));
    await pool.query("INSERT INTO schema_migrations (id) VALUES ($1) ON CONFLICT DO NOTHING", [file]);
  }
}

async function signup(suffix: string, role: "listener" | "artist"): Promise<Auth> {
  const response = await app.inject({
    method: "POST",
    url: "/auth/signup",
    payload: {
      email: `${suffix}@example.com`,
      username: suffix,
      password: "password1",
      ageConfirmed: true,
      role,
    },
  });
  assert.equal(response.statusCode, 200, response.body);
  return response.json() as Auth;
}

function multipart(fields: Record<string, string>, clip: Buffer) {
  const boundary = "----undugtest";
  const chunks: Buffer[] = [];
  const push = (value: string | Buffer) => chunks.push(Buffer.isBuffer(value) ? value : Buffer.from(value));
  for (const [name, value] of Object.entries(fields)) {
    push(`--${boundary}\r\nContent-Disposition: form-data; name="${name}"\r\n\r\n${value}\r\n`);
  }
  push(`--${boundary}\r\nContent-Disposition: form-data; name="clip"; filename="clip.m4a"\r\nContent-Type: audio/mp4\r\n\r\n`);
  push(clip);
  push(`\r\n--${boundary}--\r\n`);
  return {
    payload: Buffer.concat(chunks),
    headers: { "content-type": `multipart/form-data; boundary=${boundary}` },
  };
}

before(async () => {
  await migrate();
  await app.ready();
});

after(async () => {
  await app.close();
});

test("artist signup assigns artist role and creates an artist profile", async () => {
  const auth = await signup(`artist${Date.now()}`, "artist");
  assert.equal(auth.user.role, "artist");
  const artist = await query("SELECT id, owner_user_id FROM artists WHERE owner_user_id = $1", [auth.user.id]);
  assert.equal(artist.rowCount, 1);
});

test("listeners cannot hit artist upload endpoints", async () => {
  const listener = await signup(`listener${Date.now()}`, "listener");
  const profile = await app.inject({
    method: "PUT",
    url: "/artist/profile",
    headers: { authorization: `Bearer ${listener.token}` },
    payload: { name: "Nope" },
  });
  assert.equal(profile.statusCode, 403);
  const body = multipart({ title: "Nope", rightsAttested: "true", primaryGenre: "rap" }, Buffer.from("clip"));
  const upload = await app.inject({
    method: "POST",
    url: "/submissions",
    headers: { authorization: `Bearer ${listener.token}`, ...body.headers },
    payload: body.payload,
  });
  assert.equal(upload.statusCode, 403);
});

test("artist can post a clip, admin can approve it, and it enters the catalog", async () => {
  const artist = await signup(`poster${Date.now()}`, "artist");
  await app.inject({
    method: "PUT",
    url: "/artist/profile",
    headers: { authorization: `Bearer ${artist.token}` },
    payload: { name: "Poster", bio: "New artist", genres: ["rap"], links: "https://example.com" },
  });
  const body = multipart(
    {
      title: "Night Window",
      primaryGenre: "rap",
      rightsAttested: "true",
      contributors: "Poster",
      sampleDisclosure: "None",
      unreleased: "true",
    },
    Buffer.from("fake-m4a-clip"),
  );
  const posted = await app.inject({
    method: "POST",
    url: "/submissions",
    headers: { authorization: `Bearer ${artist.token}`, ...body.headers },
    payload: body.payload,
  });
  assert.equal(posted.statusCode, 200, posted.body);
  const submission = posted.json() as { id: string; status: string };
  assert.equal(submission.status, "pending");

  const mine = await app.inject({
    method: "GET",
    url: "/submissions",
    headers: { authorization: `Bearer ${artist.token}` },
  });
  assert.equal(mine.statusCode, 200);
  assert.ok((mine.json() as { submissions: { id: string }[] }).submissions.some((row) => row.id === submission.id));

  const adminId = crypto.randomUUID();
  await query(
    "INSERT INTO users (id, email, username, password_hash, role) VALUES ($1, $2, $3, $4, 'admin')",
    [adminId, `admin${Date.now()}@example.com`, `admin${Date.now()}`, "x"],
  );
  const { signToken } = await import("../src/auth.js");
  const adminToken = signToken({ id: adminId, email: "admin@example.com", username: "admin", role: "admin", banned: false });
  const pending = await app.inject({
    method: "GET",
    url: "/admin/submissions",
    headers: { authorization: `Bearer ${adminToken}` },
  });
  assert.equal(pending.statusCode, 200);
  assert.ok((pending.json() as { submissions: { id: string }[] }).submissions.some((row) => row.id === submission.id));

  const approved = await app.inject({
    method: "POST",
    url: `/admin/submissions/${submission.id}/approve`,
    headers: { authorization: `Bearer ${adminToken}` },
    payload: {},
  });
  assert.equal(approved.statusCode, 200, approved.body);

  const listener = await signup(`cratefan${Date.now()}`, "listener");
  await app.inject({
    method: "PUT",
    url: "/profile",
    headers: { authorization: `Bearer ${listener.token}` },
    payload: { onboardingComplete: true, favoriteGenres: ["rap"] },
  });
  const catalog = await app.inject({
    method: "GET",
    url: "/catalog",
    headers: { authorization: `Bearer ${listener.token}` },
  });
  assert.equal(catalog.statusCode, 200);
  assert.ok((catalog.json() as { tracks: { id: string }[] }).tracks.some((track) => track.id === submission.id));

  const stats = await app.inject({
    method: "GET",
    url: `/artists/${artist.user.username.toLowerCase().replace(/[^a-z0-9]+/g, "-")}/stats`,
    headers: { authorization: `Bearer ${artist.token}` },
  });
  assert.equal(stats.statusCode, 200, stats.body);
});

test("delete account removes the user, artist tracks, and invalidates the token", async () => {
  const artist = await signup(`gone${Date.now()}`, "artist");
  const body = multipart({ title: "Delete Me", primaryGenre: "rap", rightsAttested: "true" }, Buffer.from("clip"));
  const posted = await app.inject({
    method: "POST",
    url: "/submissions",
    headers: { authorization: `Bearer ${artist.token}`, ...body.headers },
    payload: body.payload,
  });
  assert.equal(posted.statusCode, 200, posted.body);
  const submission = posted.json() as { id: string };

  const deleted = await app.inject({
    method: "DELETE",
    url: "/auth/account",
    headers: { authorization: `Bearer ${artist.token}` },
  });
  assert.equal(deleted.statusCode, 200, deleted.body);

  const me = await app.inject({
    method: "GET",
    url: "/me",
    headers: { authorization: `Bearer ${artist.token}` },
  });
  assert.equal(me.statusCode, 401);
  const user = await query("SELECT id FROM users WHERE id = $1", [artist.user.id]);
  assert.equal(user.rowCount, 0);
  const leftover = await query("SELECT id FROM submissions WHERE id = $1", [submission.id]);
  assert.equal(leftover.rowCount, 0);
});

test("admins can delete accounts from the users panel", async () => {
  const target = await signup(`adminremoves${Date.now()}`, "listener");
  const adminID = crypto.randomUUID();
  const adminName = `adminremove${Date.now()}`;
  await query(
    "INSERT INTO users (id, email, username, password_hash, role) VALUES ($1, $2, $3, $4, 'admin')",
    [adminID, `${adminName}@example.com`, adminName, "x"],
  );
  const { signToken } = await import("../src/auth.js");
  const adminToken = signToken({
    id: adminID,
    email: `${adminName}@example.com`,
    username: adminName,
    role: "admin",
    banned: false,
  });

  const denied = await app.inject({
    method: "DELETE",
    url: `/admin/users/${target.user.id}`,
    headers: { authorization: `Bearer ${target.token}` },
  });
  assert.equal(denied.statusCode, 403);

  const deleted = await app.inject({
    method: "DELETE",
    url: `/admin/users/${target.user.id}`,
    headers: { authorization: `Bearer ${adminToken}` },
  });
  assert.equal(deleted.statusCode, 200, deleted.body);
  const account = await query("SELECT id FROM users WHERE id = $1", [target.user.id]);
  assert.equal(account.rowCount, 0);
});
