import crypto from "node:crypto";
import bcrypt from "bcryptjs";
import jwt from "jsonwebtoken";
import type { FastifyReply, FastifyRequest } from "fastify";
import { query } from "./db.js";

export type Role = "listener" | "artist" | "reviewer" | "admin";

export interface AuthUser {
  id: string;
  email: string;
  username: string;
  role: Role;
  banned: boolean;
  session_version?: number;
}

const secret = () => process.env.JWT_SECRET ?? "dev-jwt-secret-change-me";

export function signToken(user: AuthUser): string {
  return jwt.sign({ sub: user.id, role: user.role, version:user.session_version ?? 0 }, secret(), { expiresIn: "30d" });
}

export async function hashPassword(password: string): Promise<string> {
  return bcrypt.hash(password, 10);
}

export async function verifyPassword(password: string, hash: string): Promise<boolean> {
  return bcrypt.compare(password, hash);
}

export function hashToken(token: string): string {
  return crypto.createHash("sha256").update(token).digest("hex");
}

export async function userFromRequest(request: FastifyRequest): Promise<AuthUser | null> {
  const header = request.headers.authorization;
  if (!header?.startsWith("Bearer ")) return null;
  try {
    const payload = jwt.verify(header.slice(7), secret()) as { sub: string; version?:number };
    const result = await query<AuthUser>(
      "SELECT id, email, username, role, banned FROM users WHERE id = $1 AND session_version=$2 AND (verified_at IS NOT NULL OR role IN ('admin','reviewer'))",
      [payload.sub,payload.version ?? 0],
    );
    const user = result.rows[0];
    if (!user || user.banned) return null;
    return user;
  } catch {
    return null;
  }
}

export async function requireUser(request: FastifyRequest, reply: FastifyReply): Promise<AuthUser | null> {
  const user = await userFromRequest(request);
  if (!user) {
    reply.code(401).send({ error: "Sign in required" });
    return null;
  }
  return user;
}

export async function requireRole(
  request: FastifyRequest,
  reply: FastifyReply,
  roles: Role[],
): Promise<AuthUser | null> {
  const user = await requireUser(request, reply);
  if (!user) return null;
  if (!roles.includes(user.role)) {
    reply.code(403).send({ error: "Not allowed" });
    return null;
  }
  return user;
}
