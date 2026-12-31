import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import { pool, query } from "../src/db.js";

process.env.UNDUG_NO_LISTEN = "1";
process.env.JWT_SECRET ??= "test-jwt-secret";
process.env.MEDIA_SIGNING_SECRET ??= "test-media-secret";
process.env.MEDIA_STORE ??= "postgres";

import { issue } from "./mail.js";
const { app } = await import("../src/index.js");

type Auth = { token: string; user: { id: string } };
type Crate = {
  crateId: string;
  dateKey: string;
  trackIDs: string[];
  currentIndex: number;
  recapSeen: boolean;
  opened: boolean;
  decisions: { trackID: string; action: string }[];
};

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

async function seedCatalog() {
  for (let i = 1; i <= 8; i += 1) {
    const artistId = `test-artist-${i}`;
    const trackId = `test-track-${i}`;
    await query(
      `INSERT INTO artists (id, name, city, bio, genres, weekly_listeners, verified, demo)
       VALUES ($1, $2, 'Test', '', '{rap}', $3, true, true)
       ON CONFLICT (id) DO NOTHING`,
      [artistId, `Artist ${i}`, i * 10],
    );
    await query(
      `INSERT INTO tracks (id, artist_id, title, primary_genre, clip_key, status, demo)
       VALUES ($1, $2, $3, 'rap', $4, 'approved', true)
       ON CONFLICT (id) DO NOTHING`,
      [trackId, artistId, `Track ${i}`, `clips/${trackId}.m4a`],
    );
  }
}

async function signup(suffix: string): Promise<Auth> {
  const response = await app.inject({
    method: "POST",
    url: "/auth/signup",
    payload: {
      ...await issue(app,suffix),
      email: `${suffix}@example.com`,
      username: suffix,
      password: "password1",
      ageConfirmed: true,
    },
  });
  assert.equal(response.statusCode, 200, response.body);
  return response.json() as Auth;
}

async function authed(token: string, method: "GET" | "POST" | "PUT", url: string, payload?: unknown) {
  return app.inject({
    method,
    url,
    headers: { authorization: `Bearer ${token}`, "x-timezone": "America/New_York" },
    payload,
  });
}

async function finishOnboarding(token: string) {
  const response = await authed(token, "PUT", "/profile", {
    favoriteGenres: ["rap"],
    onboardingComplete: true,
    timezone: "America/New_York",
  });
  assert.equal(response.statusCode, 200, response.body);
}

before(async () => {
  await migrate();
  await seedCatalog();
  await app.ready();
});

after(async () => {
  await app.close();
  await pool.end();
});

test("restart mid-crate does not yield extra picks", async () => {
  const auth = await signup(`restart${Date.now()}`);
  await finishOnboarding(auth.token);
  const first = (await authed(auth.token, "GET", "/crate/today")).json() as Crate;
  assert.ok(first.trackIDs.length >= 2);
  const dug = (await authed(auth.token, "POST", "/crate/dig", { trackId: first.trackIDs[0], listenSeconds: 8 })).json() as Crate;
  assert.equal(dug.currentIndex, 1);

  const restarted = (await authed(auth.token, "GET", "/state")).json() as { crate: Crate };
  assert.equal(restarted.crate.crateId, first.crateId);
  assert.deepEqual(restarted.crate.trackIDs, first.trackIDs);
  assert.equal(restarted.crate.currentIndex, 1);
  assert.equal(restarted.crate.decisions.length, 1);

  const replay = await authed(auth.token, "POST", "/crate/dig", { trackId: first.trackIDs[0], listenSeconds: 8 });
  assert.equal(replay.statusCode, 200);
  assert.equal((replay.json() as Crate).currentIndex, 1);

  const skipAhead = await authed(auth.token, "POST", "/crate/skip", { trackId: first.trackIDs[2] ?? "missing", listenSeconds: 1 });
  if (first.trackIDs[2]) assert.equal(skipAhead.statusCode, 409);

  let crate = restarted.crate;
  while (crate.currentIndex < crate.trackIDs.length) {
    const trackId = crate.trackIDs[crate.currentIndex];
    crate = (await authed(auth.token, "POST", "/crate/skip", { trackId, listenSeconds: 2 })).json() as Crate;
  }
  const extra = await authed(auth.token, "POST", "/crate/dig", { trackId: first.trackIDs[0], listenSeconds: 1 });
  assert.equal((extra.json() as Crate).currentIndex, first.trackIDs.length);
  const overflow = await authed(auth.token, "POST", "/crate/skip", { trackId: "not-in-crate", listenSeconds: 1 });
  assert.equal(overflow.statusCode, 409);
});

test("double-submit is idempotent", async () => {
  const auth = await signup(`double${Date.now()}`);
  await finishOnboarding(auth.token);
  const crate = (await authed(auth.token, "GET", "/crate/today")).json() as Crate;
  const trackId = crate.trackIDs[0];
  const first = (await authed(auth.token, "POST", "/crate/dig", { trackId, listenSeconds: 5 })).json() as Crate;
  const second = (await authed(auth.token, "POST", "/crate/dig", { trackId, listenSeconds: 5 })).json() as Crate;
  assert.equal(first.currentIndex, 1);
  assert.equal(second.currentIndex, 1);
  assert.equal(second.decisions.length, 1);
  const saved = await query("SELECT track_id FROM saved_records WHERE user_id = $1", [auth.user.id]);
  assert.equal(saved.rowCount, 1);
});

test("undo works and persists", async () => {
  const auth = await signup(`undo${Date.now()}`);
  await finishOnboarding(auth.token);
  const crate = (await authed(auth.token, "GET", "/crate/today")).json() as Crate;
  await authed(auth.token, "POST", "/crate/dig", { trackId: crate.trackIDs[0], listenSeconds: 9 });
  const undone = (await authed(auth.token, "POST", "/crate/undo", {})).json() as Crate;
  assert.equal(undone.currentIndex, 0);
  assert.equal(undone.decisions.length, 0);
  const again = (await authed(auth.token, "GET", "/crate/today")).json() as Crate;
  assert.equal(again.currentIndex, 0);
  assert.equal(again.trackIDs[0], crate.trackIDs[0]);
  const saved = await query("SELECT track_id FROM saved_records WHERE user_id = $1", [auth.user.id]);
  assert.equal(saved.rowCount, 0);
});

test("new day yields a new crate", async () => {
  const auth = await signup(`newday${Date.now()}`);
  await finishOnboarding(auth.token);
  const today = (await authed(auth.token, "GET", "/crate/today")).json() as Crate;
  await query("UPDATE daily_crates SET day = day - 1 WHERE user_id = $1", [auth.user.id]);
  await query("UPDATE crate_history SET day = day - 1 WHERE user_id = $1", [auth.user.id]);
  await query("UPDATE crate_events SET day = day - 1 WHERE user_id = $1", [auth.user.id]);
  const next = (await authed(auth.token, "GET", "/crate/today")).json() as Crate;
  assert.notEqual(next.crateId, today.crateId);
  assert.equal(next.dateKey, today.dateKey);
  assert.equal(next.currentIndex, 0);
  const previous = await query<{ day: string }>("SELECT day::text FROM daily_crates WHERE id = $1", [today.crateId]);
  assert.notEqual(previous.rows[0]?.day, next.dateKey);
  const history = (await authed(auth.token, "GET", "/crate/history")).json() as { history: { dateKey: string }[] };
  assert.ok(history.history.length >= 2);
});
