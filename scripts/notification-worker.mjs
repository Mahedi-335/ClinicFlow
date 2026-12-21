#!/usr/bin/env node
/**
 * ClinicFlow notification worker (Phase 10): logs in as a service
 * user and calls POST /notifications/process-due on an interval so
 * scheduled reminders/results are sent through the configured
 * provider adapter. Run one worker per organization (the API is
 * tenant-scoped); for several clinics run several processes with
 * different env, or schedule with cron/systemd (docs/deployment-runbook.md).
 *
 * Env:
 *   API_BASE                  default http://127.0.0.1:3000/api/v1
 *   WORKER_ORG_SLUG           required
 *   WORKER_EMAIL              required (user with notification
 *                             processing permission, e.g. clinic
 *                             administrator or owner)
 *   WORKER_PASSWORD           required, never logged
 *   WORKER_INTERVAL_SECONDS   default 60
 *   WORKER_BATCH_LIMIT        default 50
 *   WORKER_ONCE=1             process once and exit (cron mode)
 */
const base = process.env.API_BASE ?? "http://127.0.0.1:3000/api/v1";
const slug = process.env.WORKER_ORG_SLUG;
const email = process.env.WORKER_EMAIL;
const password = process.env.WORKER_PASSWORD;
const intervalMs = Number(process.env.WORKER_INTERVAL_SECONDS ?? 60) * 1000;
const limit = Number(process.env.WORKER_BATCH_LIMIT ?? 50);
if (!slug || !email || !password) {
  console.error("WORKER_ORG_SLUG, WORKER_EMAIL and WORKER_PASSWORD are required");
  process.exit(1);
}

let accessToken = null;

async function login() {
  const res = await fetch(`${base}/auth/login`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ organizationSlug: slug, email, password }),
  });
  const body = await res.json().catch(() => null);
  if (res.status !== 200 || !body?.accessToken) {
    throw new Error(`worker login failed: HTTP ${res.status}`);
  }
  accessToken = body.accessToken;
}

async function processDue() {
  if (!accessToken) await login();
  let res = await fetch(`${base}/notifications/process-due`, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: `Bearer ${accessToken}`,
    },
    body: JSON.stringify({ limit }),
  });
  if (res.status === 401) {
    await login();
    res = await fetch(`${base}/notifications/process-due`, {
      method: "POST",
      headers: {
        "content-type": "application/json",
        authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({ limit }),
    });
  }
  const body = await res.json().catch(() => null);
  if (!res.ok) throw new Error(`process-due failed: HTTP ${res.status}`);
  console.log(
    `[notification-worker] ${new Date().toISOString()} org=${slug} ` +
      `processed=${body?.processed ?? 0} sent=${body?.sent ?? 0} ` +
      `delivered=${body?.delivered ?? 0} failed=${body?.failed ?? 0} ` +
      `suppressed=${body?.suppressed ?? 0}`,
  );
}

if (process.env.WORKER_ONCE === "1") {
  await processDue();
} else {
  console.log(
    `[notification-worker] org=${slug} interval=${intervalMs / 1000}s batch=${limit}`,
  );
  for (;;) {
    try {
      await processDue();
    } catch (error) {
      console.error(`[notification-worker] ${error.message}; retrying next interval`);
      accessToken = null;
    }
    await new Promise((resolve) => setTimeout(resolve, intervalMs));
  }
}
