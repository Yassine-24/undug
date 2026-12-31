import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import { pool, query } from "../src/db.js";

process.env.UNDUG_NO_LISTEN = "1";
process.env.JWT_SECRET ??= "test-jwt-secret";
process.env.MEDIA_SIGNING_SECRET ??= "test-media-secret";
process.env.MEDIA_STORE ??= "postgres";
process.env.PERSONALIZED_PICKS ??= "1";

import { issue } from "./mail.js";
const { app } = await import("../src/index.js");

type Auth = { token: string; user: { id: string } };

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

async function seedWideCatalog() {
  for (let i = 1; i <= 20; i += 1) {
    const artistId = `pick-artist-${i}`;
    const trackId = `pick-track-${i}`;
    await query(
      `INSERT INTO artists (id, name, city, bio, genres, weekly_listeners, verified, demo)
       VALUES ($1, $2, 'Test', '', '{rap}', $3, true, true)
       ON CONFLICT (id) DO NOTHING`,
      [artistId, `Pick Artist ${i}`, i * 7],
    );
    await query(
      `INSERT INTO tracks (id, artist_id, title, primary_genre, descriptors, clip_key, status, demo)
       VALUES ($1, $2, $3, 'rap', '{melodic}', $4, 'approved', true)
       ON CONFLICT (id) DO NOTHING`,
      [trackId, artistId, `Pick Track ${i}`, `clips/${trackId}.m4a`],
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

before(async () => {
  await migrate();
  await seedWideCatalog();
  await app.ready();
});

after(async () => {
  await app.close();
  await pool.end();
});

test("issued daily crates stay stable and extras exclude assigned artists", async () => {
  const auth = await signup(`picks${Date.now()}`);
  await authed(auth.token, "PUT", "/profile", {
    favoriteGenres: ["rap"],
    favoriteArtistIds: ["pick-artist-1"],
    onboardingComplete: true,
    timezone: "America/New_York",
  });
  const first = (await authed(auth.token, "GET", "/crate/today")).json() as { crateId: string; trackIDs: string[] };
  const again = (await authed(auth.token, "GET", "/crate/today")).json() as { crateId: string; trackIDs: string[] };
  assert.deepEqual(again.trackIDs, first.trackIDs);
  assert.equal(first.trackIDs.length,5);
  const early=await app.inject({method:"POST",url:"/crate/extras",headers:{authorization:"Bearer "+auth.token},payload:{requestId:"too-early"}});
  assert.equal(early.statusCode,409);
  const artists = await query<{ artist_id: string }>("SELECT artist_id FROM tracks WHERE id = ANY($1::text[])", [first.trackIDs]);
  assert.equal(new Set(artists.rows.map((row) => row.artist_id)).size, first.trackIDs.length);

  await query("UPDATE daily_crates SET current_index=cardinality(track_ids) WHERE user_id=$1",[auth.user.id]);
  const extras = (await authed(auth.token, "POST", "/crate/extras", { requestId: `extra-${auth.user.id}`, count: 3 })).json() as {
    batchId: string;
    trackIDs: string[];
  };
  assert.ok(extras.trackIDs.length <= 2);
  const retry = (await authed(auth.token, "POST", "/crate/extras", { requestId: `new-${auth.user.id}`, count: 3 })).json() as {
    batchId: string;
    trackIDs: string[];
  };
  assert.equal(retry.batchId, extras.batchId);
  assert.deepEqual(retry.trackIDs, extras.trackIDs);
  const extraArtists = await query<{ artist_id: string }>("SELECT artist_id FROM tracks WHERE id = ANY($1::text[])", [extras.trackIDs]);
  for (const row of extraArtists.rows) {
    assert.equal(artists.rows.some((item) => item.artist_id === row.artist_id), false);
  }
  const listed = (await authed(auth.token, "GET", "/crate/extras")).json() as { batches: { batchId: string }[] };
  assert.equal(listed.batches.length, 1);
});

test("extras decisions stay on the extra batch and retries are idempotent", async () => {
  const auth = await signup(`extradecide${Date.now()}`);
  await authed(auth.token, "PUT", "/profile", { favoriteGenres: ["rap"], onboardingComplete: true });
  const crate = (await authed(auth.token, "GET", "/crate/today")).json() as { crateId: string; trackIDs: string[]; currentIndex: number };
  await query("UPDATE daily_crates SET current_index=cardinality(track_ids) WHERE user_id=$1",[auth.user.id]);
  const extras = (await authed(auth.token, "POST", "/crate/extras", { requestId: `batch-${auth.user.id}`, count: 2 })).json() as {
    batchId: string;
    trackIDs: string[];
    currentIndex: number;
  };
  assert.ok(extras.trackIDs.length >= 1);
  const requestId = `decide-${auth.user.id}`;
  const first = (await authed(auth.token, "POST", "/crate/dig", {
    trackId: extras.trackIDs[0],
    listenSeconds: 6,
    requestId,
    batchId: extras.batchId,
    expectedIndex: 0,
  })).json() as { batchId: string; currentIndex: number };
  const retry = (await authed(auth.token, "POST", "/crate/dig", {
    trackId: extras.trackIDs[0],
    listenSeconds: 6,
    requestId,
    batchId: extras.batchId,
    expectedIndex: 0,
  })).json() as { batchId: string; currentIndex: number };
  assert.equal(first.batchId, extras.batchId);
  assert.equal(first.currentIndex, 1);
  assert.equal(retry.currentIndex, 1);
  const daily = (await authed(auth.token, "GET", "/crate/today")).json() as { currentIndex: number; crateId: string };
  assert.equal(daily.crateId, crate.crateId);
  assert.equal(daily.currentIndex, crate.trackIDs.length);
  const snapshot=(await authed(auth.token,"GET","/state")).json();
  assert.equal(snapshot.extras.length,1);
  assert.equal(snapshot.extras[0].decisions[0].trackID,extras.trackIDs[0]);
});

test("revisit playback IDs are unique and legacy revisits still work", async () => {
  const auth = await signup(`revisit${Date.now()}`);
  await authed(auth.token, "PUT", "/profile", { favoriteGenres: ["rap"], onboardingComplete: true });
  const crate = (await authed(auth.token, "GET", "/crate/today")).json() as { trackIDs: string[] };
  await authed(auth.token, "POST", "/crate/dig", { trackId: crate.trackIDs[0], listenSeconds: 8 });
  const playbackId = `play-${auth.user.id}`;
  const first = await authed(auth.token, "POST", `/dug/${crate.trackIDs[0]}/revisit`, { playbackId });
  const second = await authed(auth.token, "POST", `/dug/${crate.trackIDs[0]}/revisit`, { playbackId });
  assert.equal(first.statusCode, 200);
  assert.equal(second.statusCode, 200);
  const rows = await query("SELECT playback_id FROM revisit_events WHERE user_id = $1", [auth.user.id]);
  assert.equal(rows.rowCount, 1);
  const legacy = await authed(auth.token, "POST", `/dug/${crate.trackIDs[0]}/revisit`, {});
  assert.equal(legacy.statusCode, 200);
});

test("two devices share one bonus grant and tomorrow's reserve survives",async()=>{
  const auth=await signup("concurrent"+Date.now());
  await authed(auth.token,"PUT","/profile",{onboardingComplete:true});
  const first=(await authed(auth.token,"GET","/crate/today")).json();
  for(const trackId of first.trackIDs) {
    const action=await authed(auth.token,"POST","/crate/skip",{trackId,listenSeconds:3});
    assert.equal(action.statusCode,200,action.body);
  }
  const request=(requestId:string)=>authed(auth.token,"POST","/crate/extras",{requestId,count:8});
  await query("INSERT INTO blocks(user_id,artist_id) SELECT $1,id FROM artists WHERE id NOT IN (SELECT artist_id FROM tracks WHERE id<>ALL($2::text[]) ORDER BY id LIMIT 5)",[auth.user.id,first.trackIDs]);
  assert.equal((await request("shortage")).statusCode,409);
  await query("DELETE FROM blocks WHERE user_id=$1",[auth.user.id]);
  const results=await Promise.all([request("a"),request("b")]);
  for(const response of results) {
    assert.equal(response.statusCode,200,response.body);
    assert.equal(response.json().trackIDs.length,2);
  }
  assert.equal(results[0].json().batchId,results[1].json().batchId);
  const state=(await authed(auth.token,"GET","/state")).json();
  assert.equal(state.extras.length,1);
  assert.deepEqual(state.crate.trackIDs,first.trackIDs);
  assert.equal(state.crate.decisions.length,5);
});
