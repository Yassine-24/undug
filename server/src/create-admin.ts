import "dotenv/config";
import crypto from "node:crypto";
import { pool, query } from "./db.js";
import { hashPassword } from "./auth.js";

async function createAdmin() {
  const email = (process.env.ADMIN_EMAIL ?? process.argv[2] ?? "").trim().toLowerCase();
  const password = process.env.ADMIN_PASSWORD ?? process.argv[3] ?? "";
  const username = process.env.ADMIN_USERNAME ?? "undug-admin";
  if (!email || password.length < 8) {
    console.error("Usage: ADMIN_EMAIL=... ADMIN_PASSWORD=... npm run admin:create");
    process.exit(1);
  }
  const existing = await query<{ id: string }>("SELECT id FROM users WHERE email = $1", [email]);
  if (existing.rows[0]) {
    await query("UPDATE users SET role = 'admin', password_hash = $2, banned = false WHERE email = $1", [
      email,
      await hashPassword(password),
    ]);
    console.log(`updated admin ${email}`);
  } else {
    const id = crypto.randomUUID();
    await query(
      "INSERT INTO users (id, email, username, password_hash, role) VALUES ($1, $2, $3, $4, 'admin')",
      [id, email, username, await hashPassword(password)],
    );
    await query("INSERT INTO profiles (user_id, onboarding_complete) VALUES ($1, true)", [id]);
    console.log(`created admin ${email}`);
  }
  await pool.end();
}

createAdmin().catch((error) => {
  console.error(error);
  process.exit(1);
});
