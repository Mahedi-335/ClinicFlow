#!/usr/bin/env node
/**
 * ClinicFlow local performance check (Phase 10) against PRD target
 * "standard API p95 < 500 ms under agreed load".
 *
 * Spawns the API in memory mode (or uses API_BASE if set), seeds a
 * demo clinic + patients, then measures p50/p95/max for health,
 * login, patient search, and dashboard under modest concurrency.
 * Memory mode on a dev machine is NOT production capacity proof:
 * PostgreSQL, network, and TLS will change numbers. It catches
 * order-of-magnitude regressions only. Record real numbers in
 * docs/performance.md; re-run against staging before pilot.
 *
 * Env: API_BASE (skip spawn), PERF_CONCURRENCY (default 10),
 *      PERF_REQUESTS per endpoint (default 100, login capped 24).
 */
import { spawn } from "node:child_process";
import { createServer } from "node:net";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..");
const concurrency = Number(process.env.PERF_CONCURRENCY ?? 10);
const requests = Number(process.env.PERF_REQUESTS ?? 100);

function freePort() {
  return new Promise((resolve, reject) => {
    const server = createServer();
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const { port } = server.address();
      server.close(() => resolve(port));
    });
  });
}

async function startApi() {
  if (process.env.API_BASE) return { child: null, base: process.env.API_BASE };
  const port = await freePort();
  const env = { ...process.env };
  delete env.DATABASE_URL;
  Object.assign(env, {
    PORT: String(port),
    NODE_ENV: "development",
    AUTH_STORE: "memory",
    DOCUMENT_STORAGE: "memory",
    // Load-test override for the spawned instance only; production
    // keeps strict credential limits (boot check forbids disabling).
    RATE_LIMIT_CREDENTIAL_PER_15M: "1000",
    RATE_LIMIT_GENERAL_PER_MINUTE: "100000",
  });
  const child = spawn(
    process.execPath,
    [join(repoRoot, "services", "api", "dist", "main.js")],
    { cwd: repoRoot, env, stdio: ["ignore", "pipe", "pipe"] },
  );
  const base = `http://127.0.0.1:${port}/api/v1`;
  const deadline = Date.now() + 30_000;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(`${base}/health`);
      if (res.ok) return { child, base };
    } catch {
      /* not up yet */
    }
    await new Promise((r) => setTimeout(r, 200));
  }
  child.kill("SIGKILL");
  throw new Error("API did not become healthy");
}

async function req(base, method, path, { token, body } = {}) {
  const started = performance.now();
  const res = await fetch(`${base}${path}`, {
    method,
    headers: {
      ...(body !== undefined ? { "content-type": "application/json" } : {}),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  await res.text();
  return { status: res.status, ms: performance.now() - started };
}

async function reqJson(base, method, path, options = {}) {
  const res = await fetch(`${base}${path}`, {
    method,
    headers: {
      ...(options.body !== undefined ? { "content-type": "application/json" } : {}),
      ...(options.token ? { authorization: `Bearer ${options.token}` } : {}),
    },
    body: options.body !== undefined ? JSON.stringify(options.body) : undefined,
  });
  return { status: res.status, body: await res.json().catch(() => null) };
}

function percentile(sorted, p) {
  const index = Math.min(sorted.length - 1, Math.ceil((p / 100) * sorted.length) - 1);
  return sorted[Math.max(0, index)];
}

async function measure(name, total, worker) {
  const samples = [];
  const statuses = new Map();
  let next = 0;
  async function lane() {
    while (next < total) {
      next += 1;
      const { status, ms } = await worker();
      samples.push(ms);
      statuses.set(status, (statuses.get(status) ?? 0) + 1);
    }
  }
  const started = Date.now();
  await Promise.all(
    Array.from({ length: Math.min(concurrency, total) }, () => lane()),
  );
  const wallMs = Date.now() - started;
  samples.sort((a, b) => a - b);
  const result = {
    endpoint: name,
    requests: total,
    concurrency,
    statuses: Object.fromEntries(statuses),
    p50Ms: Math.round(percentile(samples, 50) * 10) / 10,
    p95Ms: Math.round(percentile(samples, 95) * 10) / 10,
    maxMs: Math.round(samples[samples.length - 1] * 10) / 10,
    throughputPerSecond: Math.round((total / (wallMs / 1000)) * 10) / 10,
    prdP95Under500ms: percentile(samples, 95) < 500,
  };
  console.log(
    `${name}: p50=${result.p50Ms}ms p95=${result.p95Ms}ms max=${result.maxMs}ms ` +
      `${result.throughputPerSecond} req/s statuses=${JSON.stringify(result.statuses)} ` +
      `PRD p95<500ms: ${result.prdP95Under500ms ? "PASS" : "FAIL"}`,
  );
  return result;
}

const { child, base } = await startApi();
try {
  const slug = `perf-${Date.now().toString(36)}`;
  const register = await reqJson(base, "POST", "/auth/register-organization", {
    body: {
      organizationName: "Perf Clinic (demo)",
      organizationSlug: slug,
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Perf Owner",
      ownerEmail: "owner@perf.example.com",
      ownerPassword: "perf-owner-password-1",
      facility: { name: "Perf Chamber", code: "MAIN", type: "single_doctor_chamber" },
    },
  });
  if (register.status !== 201) throw new Error(`register failed ${register.status}`);
  const token = register.body.accessToken;
  const facilities = await reqJson(base, "GET", "/facilities", { token });
  const facilityId = (facilities.body.items ?? facilities.body)[0].id;
  for (let i = 1; i <= 50; i += 1) {
    await reqJson(base, "POST", "/patients", {
      token,
      body: {
        fullName: `Perf Patient ${i}`,
        dateOfBirth: "1990-01-01",
        sex: "female",
        phone: `+8801800000${String(i).padStart(3, "0")}`,
      },
    });
  }

  const results = [];
  results.push(await measure("GET /health", requests, () => req(base, "GET", "/health")));
  results.push(
    await measure("POST /auth/login", Math.min(requests, 24), () =>
      req(base, "POST", "/auth/login", {
        body: {
          organizationSlug: slug,
          email: "owner@perf.example.com",
          password: "perf-owner-password-1",
        },
      }),
    ),
  );
  results.push(
    await measure("GET /patients?query=Perf", requests, () =>
      req(base, "GET", "/patients?query=Perf&page=1&pageSize=20", { token }),
    ),
  );
  results.push(
    await measure("GET /dashboard", requests, () =>
      req(base, "GET", `/dashboard?facilityId=${facilityId}`, { token }),
    ),
  );
  console.log(
    JSON.stringify(
      {
        mode: process.env.API_BASE ? `external ${base}` : "local memory-mode API",
        note: "Local dev-machine numbers only; re-run on staging/PostgreSQL before pilot.",
        results,
      },
      null,
      2,
    ),
  );
  if (results.some((r) => !r.prdP95Under500ms)) process.exitCode = 1;
} finally {
  child?.kill("SIGTERM");
}
