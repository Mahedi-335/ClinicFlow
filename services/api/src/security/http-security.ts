import { InMemoryRateLimiter, rateLimitRules, ruleForPath, type RateLimiter } from "./rate-limit";

/**
 * HTTP hardening middleware (Phase 10), framework-light so it is
 * unit-testable with fake req/res and runs before Nest routing:
 *
 * 1. Security headers on every response (nosniff, frame-deny,
 *    referrer, permissions policy; HSTS in production; a CSP that
 *    only relaxes for the Swagger docs page).
 * 2. CORS allowlist from `CORS_ALLOWED_ORIGINS` (comma-separated).
 *    No allowlist configured = no CORS headers at all, which is
 *    correct for the Flutter app (native HTTP is not CORS-bound).
 *    A wildcard is refused in production by the boot config check.
 * 3. JSON body size limits: 1 MiB general, 16 MiB on the patient
 *    document upload route (10 MiB file = ~13.4 MiB base64). This
 *    also fixes a real gap: the framework default (~100 KiB) would
 *    have rejected legitimate document uploads.
 * 4. Rate limiting with 429 + Retry-After (see rate-limit.ts).
 *    Credential endpoints are keyed by IP + account email when the
 *    body carries one, so one attacker cannot lock out a whole
 *    clinic NAT and one account cannot be sprayed from many IPs
 *    without also hitting the per-IP counter.
 */

export interface SecurityRequest {
  method?: string;
  url?: string;
  headers: Record<string, string | string[] | undefined>;
  socket?: { remoteAddress?: string };
  ip?: string;
  body?: unknown;
  on(event: "data" | "end" | "error", listener: (chunk?: Buffer) => void): void;
}

export interface SecurityResponse {
  statusCode: number;
  setHeader(name: string, value: string): void;
  end(body?: string): void;
  on(event: "finish", listener: () => void): void;
}

export interface HttpSecurityOptions {
  production?: boolean;
  corsAllowedOrigins?: string[];
  trustProxy?: boolean;
  limiter?: RateLimiter;
  generalBodyLimitBytes?: number;
  documentBodyLimitBytes?: number;
  rateLimitDisabled?: boolean;
}

const DOCUMENT_UPLOAD = /\/patients\/[^/]+\/documents\/?$/;

export function corsOriginsFromEnv(): string[] {
  return (process.env.CORS_ALLOWED_ORIGINS ?? "")
    .split(",")
    .map((origin) => origin.trim())
    .filter((origin) => origin.length > 0);
}

function clientIp(req: SecurityRequest, trustProxy: boolean): string {
  if (trustProxy) {
    const forwarded = req.headers["x-forwarded-for"];
    const first = (Array.isArray(forwarded) ? forwarded[0] : forwarded)?.split(",")[0]?.trim();
    if (first) return first;
  }
  return req.ip ?? req.socket?.remoteAddress ?? "unknown";
}

function accountKey(body: unknown): string | null {
  if (body && typeof body === "object") {
    const record = body as Record<string, unknown>;
    for (const field of ["email", "ownerEmail"]) {
      const value = record[field];
      if (typeof value === "string" && value.length > 0) {
        return value.trim().toLowerCase().slice(0, 254);
      }
    }
  }
  return null;
}

export function createHttpSecurityMiddleware(options: HttpSecurityOptions = {}) {
  const production = options.production ?? process.env.NODE_ENV === "production";
  const origins = options.corsAllowedOrigins ?? corsOriginsFromEnv();
  const trustProxy = options.trustProxy ?? process.env.TRUST_PROXY === "1";
  const limiter = options.limiter ?? new InMemoryRateLimiter();
  const rules = rateLimitRules();
  const generalLimit = options.generalBodyLimitBytes ?? 1024 * 1024;
  const documentLimit = options.documentBodyLimitBytes ?? 16 * 1024 * 1024;
  const rateLimitDisabled = options.rateLimitDisabled ?? process.env.RATE_LIMIT_DISABLED === "1";

  return function httpSecurity(
    req: SecurityRequest,
    res: SecurityResponse,
    next: () => void,
  ): void {
    const path = (req.url ?? "/").split("?")[0];

    // --- security headers -------------------------------------------
    res.setHeader("X-Content-Type-Options", "nosniff");
    res.setHeader("X-Frame-Options", "DENY");
    res.setHeader("Referrer-Policy", "no-referrer");
    res.setHeader("Cross-Origin-Opener-Policy", "same-origin");
    res.setHeader("Permissions-Policy", "camera=(), microphone=(), geolocation=(), payment=()");
    if (production) {
      res.setHeader("Strict-Transport-Security", "max-age=31536000; includeSubDomains");
    }
    if (path.startsWith("/api/docs")) {
      // Swagger UI needs inline script/style; API JSON stays locked.
      res.setHeader(
        "Content-Security-Policy",
        "default-src 'self'; script-src 'self' 'unsafe-inline'; " +
          "style-src 'self' 'unsafe-inline'; img-src 'self' data:; " +
          "connect-src 'self'; frame-ancestors 'none'",
      );
    } else {
      res.setHeader("Content-Security-Policy", "default-src 'none'; frame-ancestors 'none'");
    }

    // --- CORS allowlist ----------------------------------------------
    const origin = req.headers["origin"];
    const originValue = Array.isArray(origin) ? origin[0] : origin;
    if (originValue && origins.includes(originValue)) {
      res.setHeader("Access-Control-Allow-Origin", originValue);
      res.setHeader("Vary", "Origin");
      res.setHeader("Access-Control-Allow-Methods", "GET, POST, PATCH, PUT, DELETE, OPTIONS");
      res.setHeader("Access-Control-Allow-Headers", "Authorization, Content-Type, Idempotency-Key");
      res.setHeader("Access-Control-Max-Age", "600");
      if (req.method === "OPTIONS") {
        res.statusCode = 204;
        res.end();
        return;
      }
    } else if (req.method === "OPTIONS" && originValue) {
      // Preflight from a non-allowlisted origin: answer without any
      // CORS grant so the browser blocks it; never reflect origin.
      res.statusCode = 204;
      res.end();
      return;
    }

    const finish = (status: number, payload: Record<string, unknown>): void => {
      res.statusCode = status;
      res.setHeader("Content-Type", "application/json");
      res.end(JSON.stringify(payload));
    };

    const applyRateLimit = (): boolean => {
      if (rateLimitDisabled) return true;
      const rule = ruleForPath(path, rules);
      const ip = clientIp(req, trustProxy);
      const subjects = [ip];
      const account = rule.name === "general" ? null : accountKey(req.body);
      if (account) subjects.push(`${ip}|${account}`, `account|${account}`);
      for (const subject of subjects) {
        const decision = limiter.hit(rule, subject);
        if (!decision.allowed) {
          res.setHeader("Retry-After", String(decision.retryAfterSeconds));
          finish(429, {
            statusCode: 429,
            message: decision.lockedOut
              ? "too many failed attempts; try again later"
              : "too many requests; try again later",
            retryAfterSeconds: decision.retryAfterSeconds,
          });
          return false;
        }
        res.on("finish", () => limiter.recordOutcome(rule, subject, res.statusCode));
      }
      return true;
    };

    // --- JSON body with size limit -----------------------------------
    const contentType = req.headers["content-type"];
    const isJson = typeof contentType === "string" && contentType.includes("application/json");
    const hasBody = req.method !== "GET" && req.method !== "HEAD" && isJson;
    if (!hasBody) {
      if (applyRateLimit()) next();
      return;
    }
    const limit = DOCUMENT_UPLOAD.test(path) ? documentLimit : generalLimit;
    const declared = Number(req.headers["content-length"] ?? NaN);
    if (Number.isFinite(declared) && declared > limit) {
      finish(413, { statusCode: 413, message: "request body too large" });
      return;
    }
    const chunks: Buffer[] = [];
    let size = 0;
    let rejected = false;
    req.on("data", (chunk) => {
      if (rejected || !chunk) return;
      size += chunk.length;
      if (size > limit) {
        rejected = true;
        finish(413, { statusCode: 413, message: "request body too large" });
        return;
      }
      chunks.push(chunk);
    });
    req.on("end", () => {
      if (rejected) return;
      const text = Buffer.concat(chunks).toString("utf8");
      if (text.length === 0) {
        req.body = {};
      } else {
        try {
          req.body = JSON.parse(text) as unknown;
        } catch {
          finish(400, { statusCode: 400, message: "request body is not valid JSON" });
          return;
        }
      }
      if (applyRateLimit()) next();
    });
    req.on("error", () => {
      if (!rejected) finish(400, { statusCode: 400, message: "request body error" });
    });
  };
}
