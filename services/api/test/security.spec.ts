import { EventEmitter } from "node:events";
import { HttpException } from "@nestjs/common";
import { describe, expect, it } from "vitest";
import {
  createHttpSecurityMiddleware,
  type SecurityRequest,
  type SecurityResponse,
} from "../src/security/http-security";
import { productionConfigProblems, redactSensitive } from "../src/security/production-config";
import { InMemoryRateLimiter, type RateLimitRule } from "../src/security/rate-limit";
import { SafeErrorFilter } from "../src/security/safe-error.filter";

/**
 * Phase 10 hardening tests: headers, CORS allowlist, body limits,
 * rate limiting + credential lockout, production secret checks,
 * redaction, and the safe error filter.
 */

class FakeResponse extends EventEmitter implements SecurityResponse {
  statusCode = 200;
  headers = new Map<string, string>();
  body = "";
  setHeader(name: string, value: string): void {
    this.headers.set(name.toLowerCase(), value);
  }
  end(body?: string): void {
    this.body = body ?? "";
    this.emit("finish");
  }
}

function fakeRequest(
  overrides: Partial<SecurityRequest> & { bodyText?: string } = {},
): SecurityRequest {
  const emitter = new EventEmitter();
  const req = Object.assign(emitter, {
    method: "GET",
    url: "/api/v1/health",
    headers: {},
    socket: { remoteAddress: "203.0.113.7" },
    ...overrides,
  }) as unknown as SecurityRequest & EventEmitter;
  if (overrides.bodyText !== undefined) {
    queueMicrotask(() => {
      req.emit("data", Buffer.from(overrides.bodyText as string));
      req.emit("end");
    });
  }
  return req;
}

function run(
  middleware: ReturnType<typeof createHttpSecurityMiddleware>,
  req: SecurityRequest,
): Promise<{ res: FakeResponse; nextCalled: boolean }> {
  return new Promise((resolve) => {
    const res = new FakeResponse();
    let nextCalled = false;
    const done = (): void => resolve({ res, nextCalled });
    res.on("finish", () => setTimeout(done, 0));
    middleware(req, res, () => {
      nextCalled = true;
      done();
    });
    setTimeout(done, 50);
  });
}

describe("security headers and CORS", () => {
  it("sets hardening headers and no CORS grant by default", async () => {
    const middleware = createHttpSecurityMiddleware({ production: true });
    const { res, nextCalled } = await run(
      middleware,
      fakeRequest({ headers: { origin: "https://evil.example.com" } }),
    );
    expect(nextCalled).toBe(true);
    expect(res.headers.get("x-content-type-options")).toBe("nosniff");
    expect(res.headers.get("x-frame-options")).toBe("DENY");
    expect(res.headers.get("referrer-policy")).toBe("no-referrer");
    expect(res.headers.get("strict-transport-security")).toContain("max-age=");
    expect(res.headers.get("content-security-policy")).toContain("default-src 'none'");
    expect(res.headers.has("access-control-allow-origin")).toBe(false);
  });

  it("grants CORS only to allowlisted origins and answers preflight", async () => {
    const middleware = createHttpSecurityMiddleware({
      corsAllowedOrigins: ["https://clinic.example.com"],
    });
    const allowed = await run(
      middleware,
      fakeRequest({
        method: "OPTIONS",
        headers: { origin: "https://clinic.example.com" },
      }),
    );
    expect(allowed.res.statusCode).toBe(204);
    expect(allowed.res.headers.get("access-control-allow-origin")).toBe(
      "https://clinic.example.com",
    );
    const denied = await run(
      middleware,
      fakeRequest({
        method: "OPTIONS",
        headers: { origin: "https://other.example.com" },
      }),
    );
    expect(denied.res.headers.has("access-control-allow-origin")).toBe(false);
  });
});

describe("body size limits", () => {
  it("rejects oversized general JSON with 413 and invalid JSON with 400", async () => {
    const middleware = createHttpSecurityMiddleware({ generalBodyLimitBytes: 16 });
    const big = await run(
      middleware,
      fakeRequest({
        method: "POST",
        url: "/api/v1/patients",
        headers: { "content-type": "application/json" },
        bodyText: JSON.stringify({ fullName: "x".repeat(100) }),
      }),
    );
    expect(big.res.statusCode).toBe(413);
    expect(big.nextCalled).toBe(false);

    const invalid = await run(
      middleware,
      fakeRequest({
        method: "POST",
        url: "/api/v1/patients",
        headers: { "content-type": "application/json" },
        bodyText: "{not json",
      }),
    );
    expect(invalid.res.statusCode).toBe(400);
  });

  it("allows the larger document-upload limit only on the documents route", async () => {
    const middleware = createHttpSecurityMiddleware({
      generalBodyLimitBytes: 16,
      documentBodyLimitBytes: 4096,
    });
    const body = JSON.stringify({ contentBase64: "a".repeat(500) });
    const upload = await run(
      middleware,
      fakeRequest({
        method: "POST",
        url: "/api/v1/patients/abc/documents",
        headers: { "content-type": "application/json" },
        bodyText: body,
      }),
    );
    expect(upload.nextCalled).toBe(true);
    const elsewhere = await run(
      middleware,
      fakeRequest({
        method: "POST",
        url: "/api/v1/patients",
        headers: { "content-type": "application/json" },
        bodyText: body,
      }),
    );
    expect(elsewhere.res.statusCode).toBe(413);
  });
});

describe("rate limiting", () => {
  const rule: RateLimitRule = {
    name: "test",
    limit: 3,
    windowMs: 60_000,
    lockoutAfterFailures: 2,
    lockoutMs: 900_000,
    maxLockoutMs: 3_600_000,
  };

  it("allows up to the limit then reports retry-after", () => {
    const limiter = new InMemoryRateLimiter();
    const now = 1_000_000;
    expect(limiter.hit(rule, "ip", now).allowed).toBe(true);
    expect(limiter.hit(rule, "ip", now).allowed).toBe(true);
    expect(limiter.hit(rule, "ip", now).allowed).toBe(true);
    const blocked = limiter.hit(rule, "ip", now);
    expect(blocked.allowed).toBe(false);
    expect(blocked.retryAfterSeconds).toBeGreaterThan(0);
    expect(limiter.hit(rule, "other-ip", now).allowed).toBe(true);
    expect(limiter.hit(rule, "ip", now + 61_000).allowed).toBe(true);
  });

  it("locks out after repeated credential failures, doubling, success clears", () => {
    const limiter = new InMemoryRateLimiter();
    const now = 2_000_000;
    limiter.hit(rule, "ip|a@example.com", now);
    limiter.recordOutcome(rule, "ip|a@example.com", 401, now);
    limiter.hit(rule, "ip|a@example.com", now);
    limiter.recordOutcome(rule, "ip|a@example.com", 401, now);
    const locked = limiter.hit(rule, "ip|a@example.com", now + 1000);
    expect(locked.allowed).toBe(false);
    expect(locked.lockedOut).toBe(true);
    expect(locked.retryAfterSeconds).toBeGreaterThan(800);

    // Success before the threshold clears the failure count.
    limiter.recordOutcome(rule, "ip|b@example.com", 401, now);
    limiter.recordOutcome(rule, "ip|b@example.com", 200, now);
    limiter.recordOutcome(rule, "ip|b@example.com", 401, now);
    expect(limiter.hit(rule, "ip|b@example.com", now).lockedOut).toBe(false);
  });

  it("middleware returns 429 with Retry-After on credential spray", async () => {
    process.env.RATE_LIMIT_CREDENTIAL_PER_15M = "2";
    try {
      const middleware = createHttpSecurityMiddleware();
      const attempt = (): Promise<{ res: FakeResponse; nextCalled: boolean }> =>
        run(
          middleware,
          fakeRequest({
            method: "POST",
            url: "/api/v1/auth/login",
            headers: { "content-type": "application/json" },
            bodyText: JSON.stringify({ email: "victim@example.com", password: "x" }),
          }),
        );
      expect((await attempt()).nextCalled).toBe(true);
      expect((await attempt()).nextCalled).toBe(true);
      const third = await attempt();
      expect(third.res.statusCode).toBe(429);
      expect(third.res.headers.get("retry-after")).toBeTruthy();
      expect(JSON.parse(third.res.body).message).toContain("too many");
    } finally {
      delete process.env.RATE_LIMIT_CREDENTIAL_PER_15M;
    }
  });
});

describe("production config and redaction", () => {
  const strongJwt = "kX9$mQ2!vR8#nL5@pW3&zT7*yH4^sD6%fG1";
  const strongKey = Buffer.from(Array.from({ length: 32 }, (_, i) => (i * 37 + 11) % 256)).toString(
    "base64",
  );

  it("refuses weak production configuration, accepts strong", () => {
    const weak = productionConfigProblems({
      NODE_ENV: "production",
      AUTH_JWT_SECRET: "clinicflow-dev-only-jwt-secret-change-me",
      AUTH_STORE: "memory",
      RATE_LIMIT_DISABLED: "1",
      CORS_ALLOWED_ORIGINS: "*",
    } as NodeJS.ProcessEnv);
    expect(weak.join(" ")).toContain("AUTH_JWT_SECRET");
    expect(weak.join(" ")).toContain("AUTH_ENCRYPTION_KEY");
    expect(weak.join(" ")).toContain("DATABASE_URL");
    expect(weak.join(" ")).toContain("AUTH_STORE=memory");
    expect(weak.join(" ")).toContain("RATE_LIMIT_DISABLED");
    expect(weak.join(" ")).toContain("wildcard");

    expect(
      productionConfigProblems({
        NODE_ENV: "production",
        AUTH_JWT_SECRET: strongJwt,
        AUTH_ENCRYPTION_KEY: strongKey,
        DATABASE_URL: "postgres://app:secret@db.internal:5432/clinicflow",
        CORS_ALLOWED_ORIGINS: "https://clinic.example.com",
      } as NodeJS.ProcessEnv),
    ).toEqual([]);
    expect(productionConfigProblems({ NODE_ENV: "development" })).toEqual([]);
  });

  it("redacts credential-shaped keys and token-like strings", () => {
    const redacted = redactSensitive({
      password: "hunter2-hunter2",
      nested: { refreshToken: "abc", note: "Bearer abcdefghijklmnopqrstuvwxyz" },
      jwt: "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.signaturepart",
      safe: "patient checked in",
    }) as Record<string, unknown>;
    expect(redacted.password).toBe("[redacted]");
    expect((redacted.nested as Record<string, unknown>).refreshToken).toBe("[redacted]");
    expect(JSON.stringify(redacted)).not.toContain("hunter2");
    expect(JSON.stringify(redacted)).not.toContain("eyJhbGciOiJIUzI1NiJ9");
    expect(redacted.safe).toBe("patient checked in");
  });
});

describe("safe error filter", () => {
  function invoke(exception: unknown): { status: number; body: Record<string, unknown> } {
    const filter = new SafeErrorFilter();
    let status = 0;
    let body: Record<string, unknown> = {};
    const response = {
      status(code: number) {
        status = code;
        return this;
      },
      json(payload: Record<string, unknown>) {
        body = payload;
      },
    };
    filter.catch(exception, {
      switchToHttp: () => ({ getResponse: () => response }),
    } as never);
    return { status, body };
  }

  it("keeps known HTTP errors, hides unexpected internals", () => {
    expect(invoke(new HttpException("missing permission: billing.create", 403))).toEqual({
      status: 403,
      body: { statusCode: 403, message: "missing permission: billing.create" },
    });
    const boom = invoke(
      new Error('relation "patients" does not exist at /srv/app/db.ts:42 password=hunter2'),
    );
    expect(boom.status).toBe(500);
    expect(boom.body.message).toBe("internal server error");
    expect(JSON.stringify(boom.body)).not.toContain("patients");
    expect(JSON.stringify(boom.body)).not.toContain("hunter2");
  });
});
