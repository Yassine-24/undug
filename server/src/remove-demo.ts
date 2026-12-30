import "dotenv/config";
import { pool, query } from "./db.js";

async function removeDemo() {
  await query("DELETE FROM tracks WHERE demo = true");
  await query("DELETE FROM artists WHERE demo = true");
  await query("DELETE FROM media_objects WHERE demo = true");
  await query("DELETE FROM users WHERE demo = true");
  console.log("removed demo artists, tracks, media, and demo users");
  await pool.end();
}

removeDemo().catch((error) => {
  console.error(error);
  process.exit(1);
});
