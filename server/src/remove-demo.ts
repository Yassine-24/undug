import {pool} from "./db.js";
import {deleteTrackRecords,deleteUnreferencedMedia} from "./cleanup.js";

const client=await pool.connect();
try {
  await client.query("BEGIN");
  const tracks=await client.query("SELECT id FROM tracks WHERE demo");
  const media=await client.query("SELECT key FROM media_objects WHERE demo");
  const artists=await client.query("SELECT id FROM artists WHERE demo");
  const users=await client.query("SELECT id FROM users WHERE demo");
  console.table({tracks:tracks.rowCount, artists:artists.rowCount, media:media.rowCount, users:users.rowCount});
  if(process.argv.includes("--apply")) {
    const conflicts=await client.query("SELECT 1 FROM tracks t JOIN artists a ON a.id=t.artist_id WHERE a.demo AND NOT t.demo LIMIT 1");
    if(conflicts.rowCount) throw new Error("A demo artist owns a real track. Resolve ownership before cleanup.");
    await deleteTrackRecords(client,tracks.rows.map(r=>r.id));
    await client.query("DELETE FROM artists WHERE demo");
    await client.query("DELETE FROM users WHERE demo");
    await deleteUnreferencedMedia(client,media.rows.map(r=>r.key));
    await client.query("COMMIT");
    console.log("Demo cleanup committed.");
  } else {
    await client.query("ROLLBACK");
    console.log("Dry run. Verify a backup before running with --apply.");
  }
} catch(error) {
  await client.query("ROLLBACK");
  throw error;
} finally {
  client.release();
  await pool.end();
}
