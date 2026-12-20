/**
 * Rate limiting (Phase 10 hardening).
 *
 * Fixed-window counters keyed by rule + subject (IP, or IP+account
 * for credential endpoints). The `RateLimiter` interface is the seam
 * for a Redis-backed implementation when the API runs more than one
 * instance: swap `InMemoryRateLimiter` for a Redis INCR/EXPIRE
 * implementation with the same `hit()` contract and no call-site
 * changes. Until then limits are per-instance, which is documented
 * in docs/security-review.md as a residual risk for multi-instance
 * deployments.
 *
 * Lockout/backoff: credential rules also count *failures* (HTTP
 * 401/403 responses). After `lockoutAfterFailures` failures inside
 * the window the subject is locked for `lockoutMs`, doubling on
 * each repeat lockout up to `maxLockoutMs`. A success clears the
 * failure counter for that subject.
 */

export interface RateLimitRule {
  /** Stable rule name, part of the counter key. */
  name: string;
  /** Max requests allowed per window. */
  limit: number;
  windowMs: number;
  /** Failures (401/403) inside a window that trigger a lockout. */
  lockoutAfterFailures?: number;
  lockoutMs?: number;
  maxLockoutMs?: number;
}

export interface RateLimitDecision {
  allowed: boolean;
  /** Seconds until the subject may retry (0 when allowed). */
  retryAfterSeconds: number;
  remaining: number;
  lockedOut: boolean;
}

export interface RateLimiter {
  /** Count one request for `subject` under `rule`. */
  hit(rule: RateLimitRule, subject: string, now?: number): RateLimitDecision;
  /** Record the outcome so credential lockout can engage/clear. */
  recordOutcome(rule: RateLimitRule, subject: string, statusCode: number, now?: number): void;
}

interface Bucket {
  windowStart: number;
  count: number;
  failures: number;
  lockedUntil: number;
  lockouts: number;
}

const MAX_BUCKETS = 50_000;

export class InMemoryRateLimiter implements RateLimiter {
  private readonly buckets = new Map<string, Bucket>();

  private bucket(key: string, now: number, windowMs: number): Bucket {
    let bucket = this.buckets.get(key);
    if (!bucket) {
      if (this.buckets.size >= MAX_BUCKETS) {
        // Bound memory under IP-spray: drop expired buckets first,
        // then oldest-inserted. Limits degrade, never crash.
        for (const [k, b] of this.buckets) {
          if (b.lockedUntil <= now && now - b.windowStart >= windowMs) {
            this.buckets.delete(k);
          }
        }
        while (this.buckets.size >= MAX_BUCKETS) {
          const oldest = this.buckets.keys().next().value;
          if (oldest === undefined) break;
          this.buckets.delete(oldest);
        }
      }
      bucket = { windowStart: now, count: 0, failures: 0, lockedUntil: 0, lockouts: 0 };
      this.buckets.set(key, bucket);
    }
    if (now - bucket.windowStart >= windowMs && bucket.lockedUntil <= now) {
      bucket.windowStart = now;
      bucket.count = 0;
      bucket.failures = 0;
    }
    return bucket;
  }

  hit(rule: RateLimitRule, subject: string, now = Date.now()): RateLimitDecision {
    const bucket = this.bucket(`${rule.name}:${subject}`, now, rule.windowMs);
    if (bucket.lockedUntil > now) {
      return {
        allowed: false,
        retryAfterSeconds: Math.ceil((bucket.lockedUntil - now) / 1000),
        remaining: 0,
        lockedOut: true,
      };
    }
    bucket.count += 1;
    if (bucket.count > rule.limit) {
      const retryMs = bucket.windowStart + rule.windowMs - now;
      return {
        allowed: false,
        retryAfterSeconds: Math.max(1, Math.ceil(retryMs / 1000)),
        remaining: 0,
        lockedOut: false,
      };
    }
    return {
      allowed: true,
      retryAfterSeconds: 0,
      remaining: rule.limit - bucket.count,
      lockedOut: false,
    };
  }

  recordOutcome(rule: RateLimitRule, subject: string, statusCode: number, now = Date.now()): void {
    if (!rule.lockoutAfterFailures) return;
    const bucket = this.bucket(`${rule.name}:${subject}`, now, rule.windowMs);
    if (statusCode >= 200 && statusCode < 300) {
      bucket.failures = 0;
      bucket.lockouts = 0;
      return;
    }
    if (statusCode !== 401 && statusCode !== 403) return;
    bucket.failures += 1;
    if (bucket.failures >= rule.lockoutAfterFailures) {
      const base = rule.lockoutMs ?? 15 * 60_000;
      const cap = rule.maxLockoutMs ?? 4 * 60 * 60_000;
      const duration = Math.min(cap, base * 2 ** bucket.lockouts);
      bucket.lockedUntil = now + duration;
      bucket.lockouts += 1;
      bucket.failures = 0;
      bucket.count = 0;
      bucket.windowStart = now;
    }
  }
}

function envInt(name: string, fallback: number): number {
  const raw = process.env[name];
  const value = raw === undefined ? NaN : Number(raw);
  return Number.isFinite(value) && value > 0 ? Math.floor(value) : fallback;
}

/**
 * Rules from env with safe defaults. Credential endpoints are
 * strict; the general API limit is generous so a busy clinic LAN
 * behind one NAT address is not throttled during normal work.
 * `RATE_LIMIT_DISABLED=1` exists for local load testing only and is
 * refused in production by the boot-time config check.
 */
export function rateLimitRules(): {
  credential: RateLimitRule;
  sensitive: RateLimitRule;
  general: RateLimitRule;
} {
  return {
    credential: {
      name: "credential",
      limit: envInt("RATE_LIMIT_CREDENTIAL_PER_15M", 30),
      windowMs: 15 * 60_000,
      lockoutAfterFailures: envInt("RATE_LIMIT_LOCKOUT_AFTER_FAILURES", 8),
      lockoutMs: envInt("RATE_LIMIT_LOCKOUT_MINUTES", 15) * 60_000,
      maxLockoutMs: 4 * 60 * 60_000,
    },
    sensitive: {
      name: "sensitive",
      limit: envInt("RATE_LIMIT_SENSITIVE_PER_HOUR", 20),
      windowMs: 60 * 60_000,
      lockoutAfterFailures: envInt("RATE_LIMIT_LOCKOUT_AFTER_FAILURES", 8),
      lockoutMs: envInt("RATE_LIMIT_LOCKOUT_MINUTES", 15) * 60_000,
      maxLockoutMs: 4 * 60 * 60_000,
    },
    general: {
      name: "general",
      limit: envInt("RATE_LIMIT_GENERAL_PER_MINUTE", 600),
      windowMs: 60_000,
    },
  };
}

/** Which rule applies to a path (already stripped of query string). */
export function ruleForPath(path: string, rules: ReturnType<typeof rateLimitRules>): RateLimitRule {
  if (
    path.endsWith("/auth/login") ||
    path.endsWith("/auth/mfa/verify") ||
    path.endsWith("/auth/refresh")
  ) {
    return rules.credential;
  }
  if (
    path.endsWith("/auth/password-reset/request") ||
    path.endsWith("/auth/password-reset/confirm") ||
    path.endsWith("/auth/invitations/accept") ||
    path.endsWith("/auth/register-organization") ||
    path.endsWith("/users/invite")
  ) {
    return rules.sensitive;
  }
  return rules.general;
}
