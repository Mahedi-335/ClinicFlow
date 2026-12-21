/**
 * Production boot-time configuration check (Phase 10 secret review).
 *
 * Fail closed: in production the API refuses to start with missing,
 * short, placeholder, or obviously-local secrets, with the volatile
 * memory store, with rate limiting disabled, or with a wildcard
 * CORS origin. Outside production this is a no-op so local demos
 * keep working with the labelled dev fallbacks.
 */

const PLACEHOLDER_MARKERS = [
  "dev-only",
  "change-me",
  "changeme",
  "local_only",
  "example",
  "placeholder",
  "password",
  "secret123",
];

function looksWeak(value: string): boolean {
  const lower = value.toLowerCase();
  if (PLACEHOLDER_MARKERS.some((marker) => lower.includes(marker))) return true;
  // Low-entropy guard: a real generated secret uses many distinct
  // characters; "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" must not pass.
  return new Set(value).size < 12;
}

function requireStrongSecret(env: NodeJS.ProcessEnv, name: string, problems: string[]): void {
  const value = env[name];
  if (!value) {
    problems.push(`${name} is not set`);
  } else if (value.length < 32) {
    problems.push(`${name} is shorter than 32 characters`);
  } else if (looksWeak(value)) {
    problems.push(`${name} looks like a placeholder or low-entropy value`);
  }
}

export function productionConfigProblems(env: NodeJS.ProcessEnv = process.env): string[] {
  if (env.NODE_ENV !== "production") return [];
  const problems: string[] = [];

  requireStrongSecret(env, "AUTH_JWT_SECRET", problems);

  const encryptionKey = env.AUTH_ENCRYPTION_KEY;
  if (!encryptionKey) {
    problems.push("AUTH_ENCRYPTION_KEY is not set");
  } else if (Buffer.from(encryptionKey, "base64").length !== 32) {
    problems.push("AUTH_ENCRYPTION_KEY must be base64-encoded 32 bytes");
  } else if (looksWeak(encryptionKey)) {
    problems.push("AUTH_ENCRYPTION_KEY looks like a placeholder value");
  }

  if (!env.DATABASE_URL) {
    problems.push("DATABASE_URL is not set (memory store is not for production)");
  }
  if (env.AUTH_STORE === "memory") {
    problems.push("AUTH_STORE=memory is forbidden in production");
  }
  if (env.RATE_LIMIT_DISABLED === "1") {
    problems.push("RATE_LIMIT_DISABLED=1 is forbidden in production");
  }
  const cors = (env.CORS_ALLOWED_ORIGINS ?? "").split(",").map((o) => o.trim());
  if (cors.includes("*")) {
    problems.push("CORS_ALLOWED_ORIGINS must not contain a wildcard in production");
  }
  if (env.DOCUMENT_STORAGE === "memory") {
    requireStrongSecret(env, "DOCUMENT_SIGNING_SECRET", problems);
  }
  if (env.NOTIFICATION_WEBHOOK_URL && !env.NOTIFICATION_WEBHOOK_TOKEN) {
    problems.push("NOTIFICATION_WEBHOOK_TOKEN is required when the webhook is set");
  }
  if (env.NOTIFICATION_WEBHOOK_URL && !env.NOTIFICATION_WEBHOOK_URL.startsWith("https://")) {
    problems.push("NOTIFICATION_WEBHOOK_URL must use https in production");
  }
  return problems;
}

export function assertProductionConfig(env: NodeJS.ProcessEnv = process.env): void {
  const problems = productionConfigProblems(env);
  if (problems.length > 0) {
    throw new Error(
      `refusing to start in production:\n- ${problems.join("\n- ")}\n` +
        "See docs/secrets.md for generation and rotation instructions.",
    );
  }
}

/**
 * Redact credential-shaped values before anything is logged or put
 * in an audit metadata bag. Keys matching password/token/secret/
 * authorization/otp/code are replaced wholesale; string values that
 * look like bearer tokens or JWTs are masked wherever they appear.
 */
const SENSITIVE_KEY = /pass|token|secret|authorization|otp|mfa|credential/i;
const JWT_LIKE = /eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}/g;
const BEARER_LIKE = /Bearer\s+[A-Za-z0-9._~+/=-]{8,}/gi;
const ASSIGNMENT_LIKE = /(password|passwd|secret|token|api[-_]?key)\s*[:=]\s*\S+/gi;

export function redactSensitive(value: unknown): unknown {
  if (typeof value === "string") {
    return value
      .replace(JWT_LIKE, "[redacted-jwt]")
      .replace(BEARER_LIKE, "Bearer [redacted]")
      .replace(ASSIGNMENT_LIKE, "$1=[redacted]");
  }
  if (Array.isArray(value)) return value.map((item) => redactSensitive(item));
  if (value && typeof value === "object") {
    const out: Record<string, unknown> = {};
    for (const [key, entry] of Object.entries(value as Record<string, unknown>)) {
      out[key] = SENSITIVE_KEY.test(key) ? "[redacted]" : redactSensitive(entry);
    }
    return out;
  }
  return value;
}
