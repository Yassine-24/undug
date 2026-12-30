import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { query } from "./db.js";

export interface MediaStore {
  put(key: string, bytes: Buffer, contentType: string, demo?: boolean): Promise<void>;
  get(key: string): Promise<{ bytes: Buffer; contentType: string } | null>;
  deletePrefix?(prefix: string): Promise<void>;
}

class PostgresMediaStore implements MediaStore {
  async put(key: string, bytes: Buffer, contentType: string, demo = false) {
    await query(
      `INSERT INTO media_objects (key, content_type, bytes, demo)
       VALUES ($1, $2, $3, $4)
       ON CONFLICT (key) DO UPDATE SET content_type = EXCLUDED.content_type, bytes = EXCLUDED.bytes, demo = EXCLUDED.demo`,
      [key, contentType, bytes, demo],
    );
  }

  async get(key: string) {
    const result = await query<{ bytes: Buffer; content_type: string }>(
      "SELECT bytes, content_type FROM media_objects WHERE key = $1",
      [key],
    );
    const row = result.rows[0];
    if (!row) return null;
    return { bytes: row.bytes, contentType: row.content_type };
  }
}

class FilesystemMediaStore implements MediaStore {
  constructor(private root: string) {
    fs.mkdirSync(root, { recursive: true });
  }

  async put(key: string, bytes: Buffer, contentType: string) {
    const file = path.join(this.root, key);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, bytes);
    fs.writeFileSync(`${file}.type`, contentType);
  }

  async get(key: string) {
    const file = path.join(this.root, key);
    if (!fs.existsSync(file)) return null;
    const typeFile = `${file}.type`;
    return {
      bytes: fs.readFileSync(file),
      contentType: fs.existsSync(typeFile) ? fs.readFileSync(typeFile, "utf8") : "application/octet-stream",
    };
  }
}

/** Placeholder for a later Cloudflare R2 bucket. Not used until MEDIA_STORE=r2 and credentials exist. */
class R2MediaStore implements MediaStore {
  async put(): Promise<void> {
    throw new Error("Cloudflare R2 storage is not configured yet");
  }
  async get(): Promise<{ bytes: Buffer; contentType: string } | null> {
    throw new Error("Cloudflare R2 storage is not configured yet");
  }
}

export function createMediaStore(): MediaStore {
  const kind = process.env.MEDIA_STORE ?? "postgres";
  if (kind === "filesystem") return new FilesystemMediaStore(process.env.MEDIA_DIR ?? path.resolve("media-data"));
  if (kind === "r2") return new R2MediaStore();
  return new PostgresMediaStore();
}

export function signMediaURL(key: string, ttlSeconds = 300): string {
  const secret = process.env.MEDIA_SIGNING_SECRET ?? "dev-media-secret";
  const expires = Math.floor(Date.now() / 1000) + ttlSeconds;
  const sig = crypto.createHmac("sha256", secret).update(`${key}:${expires}`).digest("hex");
  const base = process.env.PUBLIC_BASE_URL ?? `http://localhost:${process.env.PORT ?? 8787}`;
  return `${base}/media/${encodeURIComponent(key)}?expires=${expires}&sig=${sig}`;
}

export function verifyMediaSignature(key: string, expires: string, sig: string): boolean {
  const secret = process.env.MEDIA_SIGNING_SECRET ?? "dev-media-secret";
  const exp = Number(expires);
  if (!Number.isFinite(exp) || exp < Math.floor(Date.now() / 1000)) return false;
  const expected = crypto.createHmac("sha256", secret).update(`${key}:${expires}`).digest("hex");
  const a = Buffer.from(expected);
  const b = Buffer.from(sig);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}
