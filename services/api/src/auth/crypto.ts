import {
  createCipheriv,
  createDecipheriv,
  createHash,
  createHmac,
  randomBytes,
  timingSafeEqual,
} from "node:crypto";
import { argon2id, argon2Verify } from "hash-wasm";

/**
 * Auth cryptography.
 *
 * - Passwords: Argon2id via hash-wasm (pure WebAssembly, no native
 *   build step, so CI cannot break on node-gyp/toolchain issues).
 *   Parameters follow OWASP: 19 MiB memory, 2 iterations, p=1.
 * - Access tokens: short-lived HS256 JWTs signed with AUTH_JWT_SECRET.
 * - Refresh/reset/invite tokens: opaque random values, only their
 *   SHA-256 hash is stored.
 * - TOTP: RFC 6238 HMAC-SHA1, +/-1 step tolerance.
 * - MFA secrets: AES-256-GCM encrypted with AUTH_ENCRYPTION_KEY
 *   (base64-encoded 32 bytes).
 *
 * In production both secrets are required and the API fails closed
 * without them. Outside production a clearly-labelled dev fallback
 * is derived so local runs work; it must never be used in production.
 */

export function isProduction(): boolean {
  return process.env.NODE_ENV === "production";
}

function requiredSecret(name: string, devFallback: string): string {
  const value = process.env[name];
  if (value && value.length >= 32) return value;
  if (isProduction()) {
    throw new Error(`${name} must be set (at least 32 characters) in production`);
  }
  return devFallback;
}

export function jwtSecret(): string {
  return requiredSecret("AUTH_JWT_SECRET", "clinicflow-dev-only-jwt-secret-change-me");
}

function encryptionKey(): Buffer {
  const raw = process.env.AUTH_ENCRYPTION_KEY;
  if (raw) {
    const key = Buffer.from(raw, "base64");
    if (key.length !== 32) {
      throw new Error("AUTH_ENCRYPTION_KEY must be base64-encoded 32 bytes");
    }
    return key;
  }
  if (isProduction()) {
    throw new Error("AUTH_ENCRYPTION_KEY must be set in production");
  }
  return createHash("sha256").update("clinicflow-dev-only-encryption-key").digest();
}

export async function hashPassword(password: string): Promise<string> {
  return argon2id({
    password,
    salt: randomBytes(16),
    iterations: 2,
    parallelism: 1,
    memorySize: 19456,
    hashLength: 32,
    outputType: "encoded",
  });
}

export async function verifyPassword(
  password: string,
  encodedHash: string | null,
): Promise<boolean> {
  if (!encodedHash) return false;
  try {
    return await argon2Verify({ password, hash: encodedHash });
  } catch {
    return false;
  }
}

/** Opaque token shown to the user once; only its hash is stored. */
export function newOpaqueToken(): { token: string; tokenHash: string } {
  const token = randomBytes(32).toString("base64url");
  return { token, tokenHash: hashToken(token) };
}

export function hashToken(token: string): string {
  return createHash("sha256").update(token).digest("hex");
}

function base64urlJson(value: unknown): string {
  return Buffer.from(JSON.stringify(value)).toString("base64url");
}

export interface AccessTokenClaims {
  sub: string; // user id
  org: string; // organization id
  mid: string; // membership id
  sid: string; // session id
  iat: number;
  exp: number;
}

export const ACCESS_TOKEN_TTL_SECONDS = 15 * 60;

export function signAccessToken(
  claims: Omit<AccessTokenClaims, "iat" | "exp">,
  ttlSeconds = ACCESS_TOKEN_TTL_SECONDS,
): string {
  const now = Math.floor(Date.now() / 1000);
  const header = base64urlJson({ alg: "HS256", typ: "JWT" });
  const payload = base64urlJson({ ...claims, iat: now, exp: now + ttlSeconds });
  const signature = createHmac("sha256", jwtSecret())
    .update(`${header}.${payload}`)
    .digest("base64url");
  return `${header}.${payload}.${signature}`;
}

export function verifyAccessToken(token: string): AccessTokenClaims | null {
  const parts = token.split(".");
  if (parts.length !== 3) return null;
  const [header, payload, signature] = parts;
  const expected = createHmac("sha256", jwtSecret()).update(`${header}.${payload}`).digest();
  const given = Buffer.from(signature, "base64url");
  if (given.length !== expected.length || !timingSafeEqual(given, expected)) {
    return null;
  }
  try {
    const claims = JSON.parse(
      Buffer.from(payload, "base64url").toString("utf8"),
    ) as AccessTokenClaims;
    if (!claims.sub || !claims.org || !claims.mid || !claims.sid) return null;
    if (claims.exp <= Math.floor(Date.now() / 1000)) return null;
    return claims;
  } catch {
    return null;
  }
}

/* ------------------------------ TOTP ------------------------------ */

const BASE32_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

export function base32Encode(buffer: Buffer): string {
  let bits = 0;
  let value = 0;
  let output = "";
  for (const byte of buffer) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      output += BASE32_ALPHABET[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  if (bits > 0) output += BASE32_ALPHABET[(value << (5 - bits)) & 31];
  return output;
}

export function base32Decode(input: string): Buffer {
  const clean = input.toUpperCase().replace(/[^A-Z2-7]/g, "");
  let bits = 0;
  let value = 0;
  const bytes: number[] = [];
  for (const char of clean) {
    value = (value << 5) | BASE32_ALPHABET.indexOf(char);
    bits += 5;
    if (bits >= 8) {
      bytes.push((value >>> (bits - 8)) & 255);
      bits -= 8;
    }
  }
  return Buffer.from(bytes);
}

export function newTotpSecret(): string {
  return base32Encode(randomBytes(20));
}

export function totpCode(secretBase32: string, atMs = Date.now()): string {
  const counter = Math.floor(atMs / 1000 / 30);
  const counterBuffer = Buffer.alloc(8);
  counterBuffer.writeBigUInt64BE(BigInt(counter));
  const digest = createHmac("sha1", base32Decode(secretBase32)).update(counterBuffer).digest();
  const offset = digest[digest.length - 1] & 0x0f;
  const binary =
    ((digest[offset] & 0x7f) << 24) |
    (digest[offset + 1] << 16) |
    (digest[offset + 2] << 8) |
    digest[offset + 3];
  return String(binary % 1_000_000).padStart(6, "0");
}

export function verifyTotp(secretBase32: string, code: string, atMs = Date.now()): boolean {
  const clean = code.replace(/\s/g, "");
  if (!/^\d{6}$/.test(clean)) return false;
  for (const drift of [-30_000, 0, 30_000]) {
    const expected = totpCode(secretBase32, atMs + drift);
    if (timingSafeEqual(Buffer.from(expected), Buffer.from(clean))) return true;
  }
  return false;
}

export function newRecoveryCodes(count = 8): string[] {
  return Array.from({ length: count }, () =>
    randomBytes(6)
      .toString("hex")
      .toUpperCase()
      .replace(/(.{4})(.{4})(.{4})/, "$1-$2-$3"),
  );
}

export function hashRecoveryCode(code: string): string {
  return hashToken(code.replace(/[^A-Za-z0-9]/g, "").toUpperCase());
}

/* --------------------- Secret encryption (MFA) --------------------- */

export function encryptSecret(plaintext: string): string {
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", encryptionKey(), iv);
  const ciphertext = Buffer.concat([cipher.update(plaintext, "utf8"), cipher.final()]);
  const tag = cipher.getAuthTag();
  return [
    iv.toString("base64url"),
    tag.toString("base64url"),
    ciphertext.toString("base64url"),
  ].join(".");
}

export function decryptSecret(encoded: string): string {
  const [ivPart, tagPart, dataPart] = encoded.split(".");
  const decipher = createDecipheriv(
    "aes-256-gcm",
    encryptionKey(),
    Buffer.from(ivPart, "base64url"),
  );
  decipher.setAuthTag(Buffer.from(tagPart, "base64url"));
  return Buffer.concat([
    decipher.update(Buffer.from(dataPart, "base64url")),
    decipher.final(),
  ]).toString("utf8");
}
