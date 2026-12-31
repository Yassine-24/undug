import {readFileSync} from "node:fs";
const silence=readFileSync("test/fixtures/silence.m4a");
import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import crypto from "node:crypto";
import { pool, query } from "../src/db.js";

process.env.UNDUG_NO_LISTEN = "1";
process.env.JWT_SECRET ??= "test-jwt-secret";
process.env.MEDIA_SIGNING_SECRET ??= "test-media-secret";
process.env.MEDIA_STORE ??= "postgres";

import { issue } from "./mail.js";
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
      ...await issue(app,suffix),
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
  await pool.end();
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
  const body = multipart({ title: "Nope", rightsAttested: "true", primaryGenre: "rap" }, silence);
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
    payload: { name: "Poster", city:"Orlando", bio: "New artist", genres: ["rap"], links: "https://example.com" },
  });
  const body = multipart(
    {
      title: "Night Window",
      secondaryGenre:"House", descriptors:"warm,night", explicit:"true", plannedReleaseDate:"2030-01-02",
      primaryGenre: "rap",
      rightsAttested: "true",
      contributors: "Poster",
      sampleDisclosure: "None",
      unreleased: "false", releaseURL:"https://example.com/song",
    },
    silence,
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

  const card=pending.json().submissions.find((s:any)=>s.id===submission.id);
  assert.equal(card.artistProfile.city,"Orlando");
  assert.equal(card.artistProfile.name,"Poster");
  assert.equal(card.artistProfile.bio,"New artist");
  assert.equal(card.artistProfile.links,"https://example.com");
  assert.deepEqual(card.artistProfile.genres,["rap"]);
  assert.equal(card.contributors,"Poster");
  assert.equal(card.sampleDisclosure,"None");
  assert.equal(card.rightsAttested,true);
  const preview=new URL(card.clipURL,"http://localhost");
  const range=await app.inject({method:"GET",url:preview.pathname+preview.search,headers:{range:"bytes=0-15"}});
  assert.equal(range.statusCode,206);
  assert.equal(range.rawPayload.length,16);
  const approved = await app.inject({
    method: "POST",
    url: `/admin/submissions/${submission.id}/approve`,
    headers: { authorization: `Bearer ${adminToken}` },
    payload: {},
  });
  assert.equal(approved.statusCode, 200, approved.body);
  const stale=await app.inject({method:"POST",url:"/admin/submissions/"+submission.id+"/reject",headers:{authorization:"Bearer "+adminToken},payload:{reason:"stale"}});
  assert.equal(stale.statusCode,409);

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
  const published=catalog.json().tracks.find((t:any)=>t.id===submission.id);
  for (const key of ["title","primaryGenre","secondaryGenre","descriptors","explicit","unreleased","plannedReleaseDate"])
    assert.deepEqual(published[key],card[key],key);
  assert.equal(published.artistId,card.artistProfile.id);
  assert.equal(published.releaseURL,"https://example.com/song");
  assert.equal(published.secondaryGenre,"House");
  assert.deepEqual(published.descriptors,["warm","night"]);
  assert.equal(published.explicit,true);
  assert.equal(published.plannedReleaseDate.slice(0,10),"2030-01-02");
  assert.ok((catalog.json() as { tracks: { id: string }[] }).tracks.some((track) => track.id === submission.id));
  const listen=await app.inject({method:"POST",url:"/listens",headers:{authorization:"Bearer "+listener.token},payload:{trackId:published.id,artistId:published.artistId,activeSeconds:10}});
  assert.equal(listen.statusCode,200,listen.body);
  const updated=await app.inject({method:"GET",url:"/catalog",headers:{authorization:"Bearer "+listener.token}});
  const publicProfile=updated.json().artists.find((a:any)=>a.id===published.artistId);
  assert.equal(publicProfile.weeklyListeners,1);
  for (const field of ["city","name","bio","links","genres"]) assert.deepEqual(publicProfile[field],card.artistProfile[field]);
  const removed=await app.inject({method:"POST",url:"/submissions/"+submission.id+"/withdraw",headers:{authorization:"Bearer "+artist.token},payload:{}});
  assert.equal(removed.statusCode,200,removed.body);
  assert.equal((await query("SELECT id FROM tracks WHERE id=$1",[submission.id])).rowCount,0);
  assert.equal((await app.inject({method:"GET",url:preview.pathname+preview.search})).statusCode,404);

  const stats = await app.inject({
    method: "GET",
    url: `/artists/${artist.user.username.toLowerCase().replace(/[^a-z0-9]+/g, "-")}/stats`,
    headers: { authorization: `Bearer ${artist.token}` },
  });
  assert.equal(stats.statusCode, 200, stats.body);
});

test("delete account removes the user, artist tracks, and invalidates the token", async () => {
  const artist = await signup(`gone${Date.now()}`, "artist");
  const body = multipart({ title: "Delete Me", primaryGenre: "rap", rightsAttested: "true" }, silence);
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

test("signup requires age, invitation and one valid code, recovery revokes old sessions",async()=>{
  const suffix="verify"+Date.now(),email=suffix+"@example.com";
  const proof=await issue(app,suffix);
  const payload={email,username:suffix,password:"password1",ageConfirmed:true,role:"artist",...proof};
  const send=(fields:object)=>app.inject({method:"POST",url:"/auth/signup",payload:{...payload,...fields}});
  for(const fields of [{ageConfirmed:false},{invite:"invalid"},{code:"000000"},{code:""}])
    assert.equal((await send(fields)).statusCode,400);
  assert.equal((await query("SELECT id FROM users WHERE email=$1",[email])).rowCount,0);
  const completed=await Promise.all([send({}),send({})]);
  assert.deepEqual(completed.map(r=>r.statusCode).sort(),[200,400]);
  const token=completed.find(r=>r.statusCode===200)!.json().token;
  const recovery=await issue(app,suffix,"reset");
  const reset=await app.inject({method:"POST",url:"/auth/reset",payload:{email,code:recovery.code,password:"updatedPassword"}});
  assert.equal(reset.statusCode,200);
  assert.equal((await app.inject({method:"GET",url:"/submissions",headers:{authorization:"Bearer "+token}})).statusCode,401);
  const expired="expired"+Date.now(),code=await issue(app,expired);
  await query("UPDATE email_codes SET sent_at=now()-interval '11 minutes' WHERE email=$1",[expired+"@example.com"]);
  assert.equal((await send({...code,email:expired+"@example.com",username:expired})).statusCode,400);
});

test("artist photo replacement and removal clear stale media",async()=>{
  const artist=await signup("portrait"+Date.now(),"artist");
  const headers={authorization:"Bearer "+artist.token};
  const sharp=(await import("sharp")).default;
  const bytes=await sharp({create:{width:1800,height:1600,channels:3,background:"orange"}}).png().toBuffer();
  const upload=async()=>{
    const file=multipart({},bytes);
    const response=await app.inject({method:"POST",url:"/artist/photo",headers:{...headers,...file.headers},payload:file.payload});
    assert.equal(response.statusCode,200,response.body);
    return (await query("SELECT artwork_key FROM artists WHERE owner_user_id=$1",[artist.user.id])).rows[0].artwork_key;
  };
  const first=await upload(), second=await upload();
  assert.notEqual(first,second);
  const rows=await query("SELECT bytes FROM media_objects WHERE key IN ($1,$2)",[first,second]);
  assert.equal(rows.rowCount,1);
  const metadata=await sharp(rows.rows[0].bytes).metadata();
  assert.equal(metadata.width,1536);
  assert.equal(metadata.height,1536);
  assert.equal((await app.inject({method:"DELETE",url:"/artist/photo",headers})).statusCode,200);
  assert.equal((await query("SELECT key FROM media_objects WHERE key=$1",[second])).rowCount,0);
});

test("reject invalid audio, review background, reject and resubmit",async()=>{
  const artist=await signup("resubmit"+Date.now(),"artist");
  const headers={authorization:"Bearer "+artist.token};
  const upload=(url:string,data:Buffer)=>{
    const file=multipart({title:"Pilot",primaryGenre:"Pop",rightsAttested:"true",sampleDisclosure:"None"},data);
    return app.inject({method:"POST",url,headers:{...headers,...file.headers},payload:file.payload});
  };
  assert.equal((await upload("/submissions",Buffer.from("not audio"))).statusCode,400);
  const sharp=(await import("sharp")).default;
  const photo=await sharp({create:{width:400,height:400,channels:3,background:"orange"}}).png().toBuffer();
  for(const path of ["/artist/background","/artist/photo","/profile/photo"]) {
    const res=await upload(path,photo);
    assert.equal(res.statusCode,200,res.body);
  }
  const submitted=await upload("/submissions",silence);
  const id=submitted.json().id;
  const reviewer=await signup("reviewer"+Date.now(),"listener");
  await query("UPDATE users SET role='reviewer' WHERE id=$1",[reviewer.user.id]);
  const reviewHeaders={authorization:"Bearer "+reviewer.token};
  const queue=await app.inject({method:"GET",url:"/admin/submissions",headers:reviewHeaders});
  const item=queue.json().submissions.find((row:any)=>row.id===id);
  assert.ok(item.artistProfile.backgroundURL);
  assert.ok(item.artistProfile.artworkURL);
  assert.ok(item.artworkURL);
  const rejected=await app.inject({method:"POST",url:"/admin/submissions/"+id+"/reject",headers:reviewHeaders,payload:{reason:"Update credits"}});
  assert.equal(rejected.statusCode,200);
  const mine=await app.inject({method:"GET",url:"/submissions",headers});
  assert.equal(mine.json().submissions[0].reviewerNote,"Update credits");
  assert.equal((await query("SELECT id FROM tracks WHERE id=$1",[id])).rowCount,0);
  const retry=await upload("/submissions",silence);
  assert.equal(retry.json().status,"pending");
  assert.notEqual(retry.json().id,id);
  for(const path of ["/artist/background","/artist/photo","/profile/photo"]) {
    assert.equal((await app.inject({method:"DELETE",url:path,headers})).statusCode,200);
  }
});

test("login accepts a trimmed username or email and rejects the wrong password", async () => {
  const name = "MixedCase" + Date.now();
  const account = await signup(name, "listener");
  for (const identifier of [name.toUpperCase(), "  "+name+"  ", name+"@example.com"]) {
    const result = await app.inject({method:"POST",url:"/auth/login",payload:{email:identifier,password:"password1"}});
    assert.equal(result.statusCode,200,result.body);
    assert.equal(result.json().user.id,account.user.id);
  }
  const denied = await app.inject({method:"POST",url:"/auth/login",payload:{identifier:name,password:"wrong"}});
  assert.equal(denied.statusCode,401);
});
