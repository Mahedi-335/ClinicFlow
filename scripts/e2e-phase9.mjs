#!/usr/bin/env node
/**
 * ClinicFlow Phase 9 end-to-end proof (LOCAL only, no network beyond
 * 127.0.0.1, no push). Exercises the exact client flows the Flutter
 * app uses against a locally spawned API in memory mode:
 *
 *   health -> register organization (+first facility) -> auth/me ->
 *   invite receptionist + doctor (tokens captured from the server's
 *   dev console-email stdout) -> accept + login -> patient register /
 *   duplicate warning / confirmDuplicate -> practitioner + assignment
 *   + availability + capacity -> slots -> book (idempotent replay) ->
 *   confirm -> check-in token -> queue list / call-next / serving ->
 *   encounter -> vitals -> note draft/sign -> allergy + prescription
 *   warning/confirm/sign/print-data -> diagnostics catalog/order/
 *   collect/processing/result/self-authorize-blocked/authorize by a
 *   different user/reviewed -> billing service/invoice/issue/partial
 *   payment (idempotent replay)/receipt -> dashboard -> notifications.
 *
 * Memory mode: AUTH_STORE=memory enables BOTH the in-memory auth
 * store and the in-memory clinic store (clinic.module.ts), as long
 * as DATABASE_URL is unset (a set DATABASE_URL wins and uses
 * PostgreSQL). Data is lost when the spawned server is killed.
 *
 * Usage:
 *   npm install
 *   npm run build          # script also builds if dist/ is missing
 *   node scripts/e2e-phase9.mjs
 * Env: E2E_PORT (default: a free ephemeral port),
 *      E2E_BUILD=1 to force `npm run build` before spawning.
 *
 * Prints PASS/FAIL per step and a final "E2E n/n PASS" summary;
 * exits nonzero if any step fails.
 */
import { spawn, spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { createServer } from "node:net";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..");
const apiEntry = join(repoRoot, "services", "api", "dist", "main.js");
const REQUEST_TIMEOUT_MS = 10_000;
const HEALTH_TIMEOUT_MS = 30_000;

/* ---------------------------------------------------------------- */
/* tiny test harness                                                 */
/* ---------------------------------------------------------------- */

let passed = 0;
let failed = 0;
const failures = [];

async function step(name, fn) {
  try {
    const detail = await fn();
    passed += 1;
    console.log(`PASS ${name}${detail ? ` — ${detail}` : ""}`);
  } catch (error) {
    failed += 1;
    failures.push(`${name}: ${error.message}`);
    console.log(`FAIL ${name} — ${error.message}`);
  }
}

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

function snippet(body) {
  const text = typeof body === "string" ? body : JSON.stringify(body);
  return (text ?? "").slice(0, 300);
}

function need(ctx, key) {
  assert(ctx[key], `prerequisite ${key} missing (earlier step failed)`);
  return ctx[key];
}

function expectStatus(res, expected, label) {
  const codes = Array.isArray(expected) ? expected : [expected];
  assert(
    codes.includes(res.status),
    `${label}: expected HTTP ${codes.join("/")}, got ${res.status}: ${snippet(res.body)}`,
  );
}

/* ---------------------------------------------------------------- */
/* server lifecycle                                                  */
/* ---------------------------------------------------------------- */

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

let serverChild = null;
let serverLog = "";
const inviteTokens = new Map(); // email -> token (dev console email)

function captureServerOutput(chunk) {
  const text = chunk.toString();
  serverLog = (serverLog + text).slice(-64_000);
  // ConsoleEmailProvider (non-production): 
  // [email:dev] invitation to <org> for <email>: token=<token>
  for (const match of text.matchAll(
    /\[email:dev\] invitation to .* for (\S+): token=(\S+)/g,
  )) {
    inviteTokens.set(match[1].toLowerCase(), match[2]);
  }
}

async function waitForInviteToken(email, timeoutMs = 5_000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const token = inviteTokens.get(email.toLowerCase());
    if (token) return token;
    await new Promise((r) => setTimeout(r, 50));
  }
  return null;
}

async function startServer(port) {
  if (!existsSync(apiEntry) || process.env.E2E_BUILD === "1") {
    console.log("Building API (npm run build)…");
    const build = spawnSync("npm", ["run", "build"], {
      cwd: repoRoot,
      stdio: "inherit",
    });
    assert(build.status === 0, "npm run build failed; fix the build first");
    assert(existsSync(apiEntry), `built entry not found at ${apiEntry}`);
  }
  const env = { ...process.env };
  delete env.DATABASE_URL; // memory stores only engage without a DB pool
  delete env.NOTIFICATION_WEBHOOK_URL;
  delete env.NOTIFICATION_WEBHOOK_TOKEN;
  Object.assign(env, {
    PORT: String(port),
    NODE_ENV: "development", // dev console email logs invite tokens
    AUTH_STORE: "memory", // auth + clinic in-memory stores
    DOCUMENT_STORAGE: "memory",
  });
  serverChild = spawn(process.execPath, [apiEntry], {
    cwd: repoRoot,
    env,
    stdio: ["ignore", "pipe", "pipe"],
  });
  serverChild.stdout.on("data", captureServerOutput);
  serverChild.stderr.on("data", captureServerOutput);
  let exited = null;
  serverChild.once("exit", (code, signal) => {
    exited = { code, signal };
  });

  const base = `http://127.0.0.1:${port}/api/v1`;
  const deadline = Date.now() + HEALTH_TIMEOUT_MS;
  while (Date.now() < deadline) {
    if (exited) {
      throw new Error(
        `API exited before health (code=${exited.code} signal=${exited.signal}):\n${serverLog.slice(-2000)}`,
      );
    }
    try {
      const res = await fetch(`${base}/health`, {
        signal: AbortSignal.timeout(2_000),
      });
      if (res.ok) return base;
    } catch {
      /* not up yet */
    }
    await new Promise((r) => setTimeout(r, 200));
  }
  throw new Error(`API did not become healthy in ${HEALTH_TIMEOUT_MS}ms:\n${serverLog.slice(-2000)}`);
}

async function stopServer() {
  if (!serverChild || serverChild.exitCode !== null) return;
  const done = new Promise((r) => serverChild.once("exit", r));
  serverChild.kill("SIGTERM");
  const killer = setTimeout(() => serverChild?.kill("SIGKILL"), 3_000);
  await done;
  clearTimeout(killer);
}

/* ---------------------------------------------------------------- */
/* HTTP client                                                       */
/* ---------------------------------------------------------------- */

let BASE = "";

async function req(method, path, { token, body, headers } = {}) {
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers: {
      ...(body !== undefined ? { "content-type": "application/json" } : {}),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
      ...headers,
    },
    body: body !== undefined ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
  });
  const text = await res.text();
  let parsed = text;
  try {
    parsed = text ? JSON.parse(text) : null;
  } catch {
    /* keep raw text */
  }
  return { status: res.status, body: parsed };
}

/* ---------------------------------------------------------------- */
/* dates (facility timezone Asia/Dhaka)                              */
/* ---------------------------------------------------------------- */

function dhakaDate(offsetDays = 0) {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Dhaka",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(Date.now() + offsetDays * 86_400_000));
  return parts; // YYYY-MM-DD
}

function weekdayOf(dateOnly) {
  return new Date(`${dateOnly}T00:00:00Z`).getUTCDay(); // 0=Sunday
}

/* ---------------------------------------------------------------- */
/* flow                                                              */
/* ---------------------------------------------------------------- */

async function main() {
  const port = process.env.E2E_PORT ? Number(process.env.E2E_PORT) : await freePort();
  BASE = await startServer(port);
  console.log(`ClinicFlow e2e against ${BASE} (AUTH_STORE=memory, local only)\n`);

  const suffix = `${Date.now().toString(36)}${Math.floor(Math.random() * 1e4).toString(36)}`;
  const slug = `e2e-${suffix}`;
  const password = "e2e-password-10";
  const ownerEmail = `owner-${suffix}@example.com`;
  const receptionistEmail = `reception-${suffix}@example.com`;
  const doctorEmail = `doctor-${suffix}@example.com`;
  const patientPhone = `+88017${String(10_000_000 + Math.floor(Math.random() * 89_999_999))}`;

  const ctx = {}; // ids/tokens shared across steps

  await step("health", async () => {
    const res = await req("GET", "/health");
    expectStatus(res, 200, "health");
    assert(res.body?.status === "ok", `health status not ok: ${snippet(res.body)}`);
    return res.body.service ?? "";
  });

  await step("register organization + owner + first facility", async () => {
    const res = await req("POST", "/auth/register-organization", {
      body: {
        organizationName: `E2E Clinic ${suffix}`,
        organizationSlug: slug,
        timezone: "Asia/Dhaka",
        defaultCurrency: "BDT",
        defaultLocale: "en",
        ownerDisplayName: "E2E Owner",
        ownerEmail,
        ownerPassword: password,
        facility: {
          name: "E2E Main Facility",
          code: "MAIN",
          type: "multi_doctor_clinic",
          city: "Dhaka",
        },
      },
    });
    expectStatus(res, 201, "register-organization");
    assert(res.body?.accessToken, `no accessToken: ${snippet(res.body)}`);
    assert(res.body?.organization?.slug === slug, "organization slug mismatch");
    ctx.ownerToken = res.body.accessToken;
    ctx.ownerUserId = res.body.user?.id;
    return `org ${slug}`;
  });

  await step("list facilities (first facility from registration)", async () => {
    const res = await req("GET", "/facilities", { token: ctx.ownerToken });
    expectStatus(res, 200, "GET /facilities");
    const items = Array.isArray(res.body) ? res.body : res.body?.items;
    assert(Array.isArray(items) && items.length >= 1, `no facilities: ${snippet(res.body)}`);
    ctx.facilityId = items[0].id;
    assert(ctx.facilityId, "facility id missing");
    return items[0].code ?? ctx.facilityId;
  });

  await step("auth/me shows owner role + permissions", async () => {
    const res = await req("GET", "/auth/me", { token: ctx.ownerToken });
    expectStatus(res, 200, "GET /auth/me");
    assert(res.body?.email === ownerEmail, "me email mismatch");
    const roles = res.body?.roles ?? [];
    const owner = roles.find((r) => r.role === "organization_owner");
    assert(owner, `owner role missing: ${snippet(roles)}`);
    for (const perm of ["patients.create", "appointments.manage", "billing.create"]) {
      assert(owner.permissions?.includes(perm), `owner missing permission ${perm}`);
    }
    return `${owner.permissions.length} permissions`;
  });

  async function invite(email, displayName, role) {
    const res = await req("POST", "/users/invite", {
      token: ctx.ownerToken,
      // Org-wide (facilityId null): several client routes are
      // org-wide-only in the guard (patient create, allergy create,
      // diagnostics catalog have no facility source), so a
      // facility-scoped receptionist/doctor gets 403 there.
      body: { email, displayName, role, facilityId: null },
    });
    expectStatus(res, 201, `invite ${role}`);
    assert(res.body?.status === "invited", `invite status: ${snippet(res.body)}`);
    assert(res.body?.membershipId, "invite membershipId missing");
    const token = await waitForInviteToken(email);
    assert(
      token,
      `invite token for ${email} not captured from server stdout (dev console email)`,
    );
    return { membershipId: res.body.membershipId, token };
  }

  await step("invite receptionist (token via server stdout)", async () => {
    ctx.receptionistInvite = await invite(receptionistEmail, "E2E Receptionist", "receptionist");
    return "token captured";
  });

  await step("invite doctor (token via server stdout)", async () => {
    ctx.doctorInvite = await invite(doctorEmail, "E2E Doctor", "doctor");
    return "token captured";
  });

  async function acceptAndLogin(inviteInfo, email, label) {
    const accept = await req("POST", "/auth/invitations/accept", {
      body: { token: inviteInfo.token, password },
    });
    expectStatus(accept, 200, `${label} accept invitation`);
    assert(accept.body?.accessToken, `${label} accept: no accessToken`);
    const login = await req("POST", "/auth/login", {
      body: { organizationSlug: slug, email, password },
    });
    expectStatus(login, 200, `${label} login`);
    assert(login.body?.accessToken, `${label} login: no accessToken`);
    assert(!login.body?.mfaRequired, `${label} login unexpectedly requires MFA`);
    return { token: login.body.accessToken, userId: login.body.user?.id, roles: login.body.roles };
  }

  await step("receptionist accepts invitation + logs in", async () => {
    const s = await acceptAndLogin(ctx.receptionistInvite, receptionistEmail, "receptionist");
    ctx.receptionistToken = s.token;
    ctx.receptionistUserId = s.userId;
    assert(s.roles?.some((r) => r.role === "receptionist"), "receptionist role missing");
  });

  await step("doctor accepts invitation + logs in", async () => {
    const s = await acceptAndLogin(ctx.doctorInvite, doctorEmail, "doctor");
    ctx.doctorToken = s.token;
    ctx.doctorUserId = s.userId;
    assert(s.roles?.some((r) => r.role === "doctor"), "doctor role missing");
  });

  // The doctor role alone lacks diagnostics.result.authorize; grant
  // lab_reviewer as a second role so the doctor can authorize a
  // result entered by someone else (separation of duties stays).
  await step("grant doctor lab_reviewer role (for result authorization)", async () => {
    const res = await req("PUT", `/users/${ctx.doctorInvite.membershipId}/roles`, {
      token: ctx.ownerToken,
      body: {
        assignments: [
          { role: "doctor", facilityId: null },
          { role: "lab_reviewer", facilityId: null },
        ],
      },
    });
    expectStatus(res, 200, "PUT roles");
    const roles = Array.isArray(res.body) ? res.body : res.body?.roles;
    assert(
      roles?.some((r) => r.permissions?.includes("diagnostics.result.authorize")),
      `authorize permission not granted: ${snippet(res.body)}`,
    );
    // Roles resolve per request, so the existing doctor token picks
    // this up; re-login anyway to mirror a fresh client session.
    const login = await req("POST", "/auth/login", {
      body: { organizationSlug: slug, email: doctorEmail, password },
    });
    expectStatus(login, 200, "doctor re-login");
    ctx.doctorToken = login.body.accessToken;
  });

  const patientBody = {
    fullName: "E2E Patient One",
    dateOfBirth: "1990-05-17",
    sex: "female",
    phone: patientPhone,
    city: "Dhaka",
  };

  await step("receptionist registers patient", async () => {
    const res = await req("POST", "/patients", {
      token: ctx.receptionistToken,
      body: patientBody,
    });
    expectStatus(res, 201, "POST /patients");
    assert(res.body?.id, `patient id missing: ${snippet(res.body)}`);
    assert(res.body?.patientNumber, "patientNumber missing");
    ctx.patientId = res.body.id;
    return res.body.patientNumber;
  });

  await step("duplicate patient (same phone) -> 409 duplicate warning", async () => {
    const res = await req("POST", "/patients", {
      token: ctx.receptionistToken,
      body: { ...patientBody, fullName: "E2E Patient Duplicate" },
    });
    expectStatus(res, 409, "duplicate patient");
    assert(
      res.body?.code === "duplicate_patient_warning",
      `expected code duplicate_patient_warning: ${snippet(res.body)}`,
    );
    assert(
      Array.isArray(res.body?.candidates) && res.body.candidates.length >= 1,
      "duplicate candidates missing",
    );
    return res.body.code;
  });

  await step("confirmDuplicate registers the duplicate", async () => {
    const res = await req("POST", "/patients", {
      token: ctx.receptionistToken,
      body: { ...patientBody, fullName: "E2E Patient Duplicate", confirmDuplicate: true },
    });
    expectStatus(res, 201, "confirmDuplicate patient");
    assert(res.body?.id && res.body.id !== ctx.patientId, "duplicate patient id invalid");
    ctx.duplicatePatientId = res.body.id;
    return res.body.patientNumber ?? "";
  });

  await step("create practitioner (linked to doctor user)", async () => {
    const res = await req("POST", "/practitioners", {
      token: ctx.ownerToken,
      body: {
        fullName: "Dr. E2E Doctor",
        title: "Dr.",
        specialty: "General Medicine",
        registrationNumber: `REG-${suffix}`,
        consultationFeeMinor: 50_000,
        consultationFeeCurrency: "BDT",
        userId: ctx.doctorUserId,
      },
    });
    expectStatus(res, 201, "POST /practitioners");
    assert(res.body?.id, `practitioner id missing: ${snippet(res.body)}`);
    ctx.practitionerId = res.body.id;
  });

  await step("assign practitioner to facility", async () => {
    const res = await req("POST", `/practitioners/${ctx.practitionerId}/assignments`, {
      token: ctx.ownerToken,
      body: { facilityId: ctx.facilityId, isPrimary: true },
    });
    expectStatus(res, 201, "practitioner assignment");
    assert(res.body?.facilityId === ctx.facilityId, "assignment facility mismatch");
  });

  const today = dhakaDate(0);
  const tomorrow = dhakaDate(1);

  await step("weekly availability (today + tomorrow, wide hours)", async () => {
    for (const date of [today, tomorrow]) {
      const res = await req("POST", `/practitioners/${ctx.practitionerId}/availability`, {
        token: ctx.ownerToken,
        body: {
          facilityId: ctx.facilityId,
          dayOfWeek: weekdayOf(date),
          startsAt: "00:00",
          endsAt: "23:30",
          slotMinutes: 30,
          maxPatients: 100,
        },
      });
      expectStatus(res, 201, `availability ${date}`);
    }
    return `${today} (dow ${weekdayOf(today)}), ${tomorrow} (dow ${weekdayOf(tomorrow)})`;
  });

  await step("capacity rule", async () => {
    const res = await req("PUT", `/practitioners/${ctx.practitionerId}/capacity-rules`, {
      token: ctx.ownerToken,
      body: { facilityId: ctx.facilityId, maxPerSession: 100, maxPerDay: 200 },
    });
    expectStatus(res, [200, 201], "capacity rule");
    assert(res.body?.maxPerDay === 200, `capacity rule: ${snippet(res.body)}`);
  });

  await step("slots query returns an available slot", async () => {
    const qs = new URLSearchParams({
      practitionerId: ctx.practitionerId,
      facilityId: ctx.facilityId,
      from: today,
      to: tomorrow,
    });
    const res = await req("GET", `/appointments/slots?${qs}`, {
      token: ctx.receptionistToken,
    });
    expectStatus(res, 200, "GET /appointments/slots");
    const slots = (res.body?.days ?? []).flatMap((d) =>
      (d.sessions ?? []).flatMap((s) => s.slots ?? []),
    );
    const available = slots.filter((s) => s.available);
    assert(available.length > 0, `no available slots: ${snippet(res.body)}`);
    const soon = Date.now() + 2 * 60_000;
    ctx.slot =
      available.find((s) => Date.parse(s.startsAt) > soon) ?? available[0];
    return `${ctx.slot.localDate} ${ctx.slot.localStart} (${available.length} available)`;
  });

  const appointmentBody = () => {
    need(ctx, "slot");
    return {
    patientId: ctx.patientId,
    practitionerId: ctx.practitionerId,
    facilityId: ctx.facilityId,
    startsAt: ctx.slot.startsAt,
    endsAt: ctx.slot.endsAt,
    source: "booked",
    reasonCategory: "consultation",
    status: "requested",
    idempotencyKey: `e2e-appt-${suffix}`,
    };
  };

  await step("book appointment (requested, idempotency key)", async () => {
    const res = await req("POST", "/appointments", {
      token: ctx.receptionistToken,
      body: appointmentBody(),
    });
    expectStatus(res, 201, "POST /appointments");
    assert(res.body?.id, `appointment id missing: ${snippet(res.body)}`);
    assert(res.body?.status === "requested", `status: ${res.body?.status}`);
    ctx.appointmentId = res.body.id;
  });

  await step("idempotent replay returns same appointment", async () => {
    const res = await req("POST", "/appointments", {
      token: ctx.receptionistToken,
      body: appointmentBody(),
    });
    expectStatus(res, [200, 201], "appointment replay");
    assert(res.body?.id === ctx.appointmentId, "replay returned a different appointment");
    assert(res.body?.idempotentReplay === true, `idempotentReplay flag: ${snippet(res.body)}`);
  });

  await step("confirm appointment", async () => {
    const res = await req("POST", `/appointments/${ctx.appointmentId}/confirm`, {
      token: ctx.receptionistToken,
      body: {},
    });
    expectStatus(res, 200, "confirm appointment");
    assert(res.body?.status === "confirmed", `status: ${res.body?.status}`);
  });

  await step("check-in issues queue token", async () => {
    const res = await req("POST", `/appointments/${ctx.appointmentId}/check-in`, {
      token: ctx.receptionistToken,
      body: {},
    });
    expectStatus(res, 200, "check-in");
    assert(res.body?.queueId, `queueId missing: ${snippet(res.body)}`);
    assert(
      Number.isInteger(res.body?.queueEntry?.tokenNumber),
      `tokenNumber missing: ${snippet(res.body)}`,
    );
    assert(res.body.queueEntry.status === "waiting", "entry not waiting");
    ctx.queueId = res.body.queueId;
    ctx.queueEntryId = res.body.queueEntry.id;
    ctx.tokenNumber = res.body.queueEntry.tokenNumber;
    return `token ${ctx.tokenNumber}`;
  });

  await step("queue list contains the waiting entry", async () => {
    const qs = new URLSearchParams({
      facilityId: ctx.facilityId,
      practitionerId: ctx.practitionerId,
      date: need(ctx, "slot").localDate,
    });
    const res = await req("GET", `/queues?${qs}`, { token: ctx.receptionistToken });
    expectStatus(res, 200, "GET /queues");
    const entries = (res.body?.items ?? []).flatMap((q) => q.entries ?? []);
    const mine = entries.find((e) => e.id === ctx.queueEntryId);
    assert(mine, `entry not in queue list: ${snippet(res.body)}`);
    assert(mine.tokenNumber === ctx.tokenNumber, "token mismatch in queue list");
  });

  await step("call-next calls our token", async () => {
    const res = await req("POST", `/queues/${ctx.queueId}/call-next`, {
      token: ctx.receptionistToken,
      body: {},
    });
    expectStatus(res, 200, "call-next");
    assert(res.body?.queueEntry?.id === ctx.queueEntryId, "call-next entry mismatch");
    assert(res.body.queueEntry.status === "called", `status: ${res.body.queueEntry.status}`);
  });

  await step("serving starts for the entry", async () => {
    const res = await req("POST", `/queues/entries/${ctx.queueEntryId}/serving`, {
      token: ctx.doctorToken,
      body: {},
    });
    expectStatus(res, 200, "serving");
    assert(res.body?.queueEntry?.status === "serving", `status: ${snippet(res.body)}`);
  });

  await step("doctor starts encounter from appointment", async () => {
    const res = await req("POST", "/encounters", {
      token: ctx.doctorToken,
      body: { appointmentId: ctx.appointmentId, chiefComplaint: "Fever for two days" },
    });
    expectStatus(res, 201, "POST /encounters");
    assert(res.body?.encounter?.id, `encounter missing: ${snippet(res.body)}`);
    assert(res.body.encounter.status === "in_progress", "encounter not in_progress");
    assert(res.body.encounter.patientId === ctx.patientId, "encounter patient mismatch");
    ctx.encounterId = res.body.encounter.id;
  });

  await step("record vitals (BMI computed server-side)", async () => {
    const res = await req("POST", `/encounters/${ctx.encounterId}/vitals`, {
      token: ctx.doctorToken,
      body: {
        systolicBp: 120,
        diastolicBp: 80,
        pulseBpm: 72,
        temperatureValue: 37.2,
        temperatureUnit: "C",
        spo2Percent: 98,
        weightKg: 70,
        heightCm: 170,
      },
    });
    expectStatus(res, 201, "POST vitals");
    assert(typeof res.body?.bmi === "number", `bmi missing: ${snippet(res.body)}`);
    return `bmi ${res.body.bmi}`;
  });

  await step("clinical note draft PATCH (autosave)", async () => {
    const res = await req("PATCH", `/encounters/${ctx.encounterId}/note`, {
      token: ctx.doctorToken,
      body: {
        version: 1,
        content: {
          chiefComplaint: "Fever for two days",
          symptoms: "Fever, mild cough",
          examination: "Chest clear",
          assessment: "Viral fever (human-entered)",
          carePlan: "Rest, fluids, review if worse",
        },
      },
    });
    expectStatus(res, 200, "PATCH note draft");
    assert(res.body?.note?.status === "draft", `note status: ${snippet(res.body)}`);
    ctx.noteVersion = res.body.note.version;
  });

  await step("sign clinical note", async () => {
    const res = await req("POST", `/encounters/${ctx.encounterId}/note/sign`, {
      token: ctx.doctorToken,
      body: {},
    });
    expectStatus(res, 200, "sign note");
    assert(res.body?.note?.status === "final", `note status: ${snippet(res.body)}`);
    assert(res.body.note.signedAt, "note signedAt missing");
  });

  await step("record patient allergy (Penicillin)", async () => {
    const res = await req("POST", `/patients/${ctx.patientId}/allergies`, {
      token: ctx.doctorToken,
      body: { substance: "Penicillin", reaction: "Rash", severity: "moderate" },
    });
    expectStatus(res, 201, "POST allergy");
    assert(res.body?.substance === "Penicillin", `allergy: ${snippet(res.body)}`);
  });

  const prescriptionBody = (confirmAllergyWarning) => ({
    encounterId: ctx.encounterId,
    items: [
      {
        medicineName: "Penicillin V",
        genericName: "Penicillin",
        strength: "250mg",
        dosageForm: "tablet",
        dose: "1 tablet",
        route: "oral",
        frequencyCode: "1+0+1",
        frequencyText: "morning and night",
        durationDays: 5,
        foodTiming: "after_food",
      },
    ],
    advice: "Complete the course; return if rash appears.",
    confirmAllergyWarning,
  });

  await step("prescription matching allergy -> 409 allergy_warning", async () => {
    const res = await req("POST", "/prescriptions", {
      token: ctx.doctorToken,
      body: prescriptionBody(false),
    });
    expectStatus(res, 409, "prescription allergy warning");
    assert(res.body?.code === "allergy_warning", `code: ${snippet(res.body)}`);
    assert(
      Array.isArray(res.body?.warnings) && res.body.warnings.length >= 1,
      "allergy warnings missing",
    );
    return res.body.code;
  });

  await step("confirm allergy warning creates prescription draft", async () => {
    const res = await req("POST", "/prescriptions", {
      token: ctx.doctorToken,
      body: prescriptionBody(true),
    });
    expectStatus(res, 201, "POST /prescriptions confirmed");
    assert(res.body?.prescription?.id, `prescription missing: ${snippet(res.body)}`);
    assert(res.body.prescription.status === "draft", "prescription not draft");
    assert(
      res.body.prescription.allergyWarningConfirmed === true,
      "allergyWarningConfirmed not set",
    );
    ctx.prescriptionId = res.body.prescription.id;
  });

  await step("sign prescription (number allocated)", async () => {
    const res = await req("POST", `/prescriptions/${ctx.prescriptionId}/sign`, {
      token: ctx.doctorToken,
      body: { confirmAllergyWarning: true },
    });
    expectStatus(res, 200, "sign prescription");
    assert(res.body?.prescription?.status === "signed", `status: ${snippet(res.body)}`);
    assert(res.body.prescription.prescriptionNumber, "prescriptionNumber missing");
    ctx.prescriptionNumber = res.body.prescription.prescriptionNumber;
    return ctx.prescriptionNumber;
  });

  await step("prescription print-data has the number", async () => {
    const res = await req("GET", `/prescriptions/${ctx.prescriptionId}/print-data`, {
      token: ctx.doctorToken,
    });
    expectStatus(res, 200, "print-data");
    assert(
      res.body?.printData?.prescription?.prescriptionNumber === ctx.prescriptionNumber,
      `print-data number mismatch: ${snippet(res.body)}`,
    );
    assert(
      res.body.printData.patient?.fullName === patientBody.fullName,
      "print-data patient mismatch",
    );
  });

  await step("diagnostics catalog create", async () => {
    const res = await req("POST", "/diagnostics/catalog", {
      token: ctx.doctorToken,
      body: {
        code: `CBC-${suffix.toUpperCase()}`,
        name: "Complete Blood Count",
        category: "hematology",
        specimenType: "blood",
        priceMinor: 80_000,
        currency: "BDT",
        referenceRange: "WBC 4.0-11.0 x10^9/L",
        turnaroundHours: 6,
      },
    });
    expectStatus(res, 201, "POST diagnostics catalog");
    assert(res.body?.catalogItem?.id, `catalogItem missing: ${snippet(res.body)}`);
    ctx.catalogItemId = res.body.catalogItem.id;
  });

  await step("diagnostics order from encounter", async () => {
    const res = await req("POST", "/diagnostics/orders", {
      token: ctx.doctorToken,
      body: {
        encounterId: ctx.encounterId,
        catalogItemIds: [ctx.catalogItemId],
        priority: "routine",
        clinicalIndication: "Fever workup",
      },
    });
    expectStatus(res, 201, "POST diagnostics order");
    assert(res.body?.order?.id, `order missing: ${snippet(res.body)}`);
    assert(res.body.order.status === "ordered", `order status: ${res.body.order.status}`);
    assert(res.body.order.items?.length === 1, "order items missing");
    ctx.orderId = res.body.order.id;
    ctx.orderItemId = res.body.order.items[0].id;
  });

  // Owner holds diagnostics.result.enter; doctor(+lab_reviewer)
  // authorizes, so enterer != authorizer.
  await step("collect specimen (owner)", async () => {
    const res = await req("POST", `/diagnostics/order-items/${ctx.orderItemId}/collect`, {
      token: ctx.ownerToken,
      body: { specimenId: `SPEC-${suffix}` },
    });
    expectStatus(res, 200, "collect specimen");
    assert(res.body?.order?.status === "collected", `order status: ${snippet(res.body)}`);
  });

  await step("start processing (owner)", async () => {
    const res = await req("POST", `/diagnostics/order-items/${ctx.orderItemId}/processing`, {
      token: ctx.ownerToken,
      body: {},
    });
    expectStatus(res, 200, "processing");
    assert(res.body?.order?.status === "processing", `order status: ${snippet(res.body)}`);
  });

  await step("enter result (owner)", async () => {
    const res = await req("POST", `/diagnostics/order-items/${ctx.orderItemId}/result`, {
      token: ctx.ownerToken,
      body: {
        value: "7.2",
        numericValue: 7.2,
        unit: "x10^9/L",
        flag: "normal",
        interpretation: "Within reference range",
      },
    });
    expectStatus(res, 201, "enter result");
    assert(res.body?.result?.id, `result missing: ${snippet(res.body)}`);
    assert(res.body.result.resultStatus === "entered", "result not entered");
    assert(res.body.result.enteredByUserId === ctx.ownerUserId, "enterer mismatch");
    ctx.resultId = res.body.result.id;
  });

  await step("enterer cannot self-authorize -> 403", async () => {
    const res = await req("POST", `/diagnostics/results/${ctx.resultId}/authorize`, {
      token: ctx.ownerToken,
      body: {},
    });
    expectStatus(res, 403, "self-authorize");
    assert(
      res.body?.code === "result_self_authorization",
      `code: ${snippet(res.body)}`,
    );
    return res.body.code;
  });

  await step("different user (doctor) authorizes -> reviewed", async () => {
    const res = await req("POST", `/diagnostics/results/${ctx.resultId}/authorize`, {
      token: ctx.doctorToken,
      body: {},
    });
    expectStatus(res, 200, "authorize result");
    assert(res.body?.result?.resultStatus === "authorized", `result: ${snippet(res.body)}`);
    assert(
      res.body.result.authorizedByUserId === ctx.doctorUserId,
      "authorizer mismatch",
    );
    assert(res.body?.order?.status === "reviewed", `order status: ${res.body?.order?.status}`);
    const item = res.body.order.items?.find((i) => i.id === ctx.orderItemId);
    assert(item?.status === "reviewed", `item status: ${item?.status}`);
  });

  await step("billing service create", async () => {
    const res = await req("POST", "/billing/services", {
      token: ctx.ownerToken,
      body: {
        facilityId: ctx.facilityId,
        code: `CONSULT-${suffix.toUpperCase()}`,
        name: "General Consultation",
        category: "consultation",
        priceMinor: 50_000,
        currency: "BDT",
        taxRateBps: 0,
      },
    });
    expectStatus(res, 201, "POST billing service");
    assert(res.body?.id, `service id missing: ${snippet(res.body)}`);
    ctx.serviceId = res.body.id;
  });

  await step("invoice create from patient + lines (draft, server totals)", async () => {
    const res = await req("POST", "/billing/invoices", {
      token: ctx.ownerToken,
      body: {
        facilityId: ctx.facilityId,
        patientId: ctx.patientId,
        encounterId: ctx.encounterId,
        currency: "BDT",
        lines: [{ serviceCatalogItemId: ctx.serviceId, quantity: 2 }],
      },
    });
    expectStatus(res, 201, "POST invoice");
    assert(res.body?.id, `invoice id missing: ${snippet(res.body)}`);
    assert(res.body.status === "draft", `invoice status: ${res.body.status}`);
    assert(res.body.totalMinor === 100_000, `totalMinor: ${res.body.totalMinor}`);
    ctx.invoiceId = res.body.id;
    return `total ${res.body.totalMinor} minor`;
  });

  await step("issue invoice (number allocated)", async () => {
    const res = await req("POST", `/billing/invoices/${ctx.invoiceId}/issue`, {
      token: ctx.ownerToken,
      body: {},
    });
    expectStatus(res, 200, "issue invoice");
    assert(res.body?.status === "issued", `status: ${res.body?.status}`);
    assert(res.body?.invoiceNumber, "invoiceNumber missing");
    ctx.invoiceNumber = res.body.invoiceNumber;
    return ctx.invoiceNumber;
  });

  const paymentBody = {
    method: "cash",
    amountMinor: 40_000,
    reference: `E2E-${suffix}`,
    idempotencyKey: `e2e-pay-${suffix}`,
  };

  await step("partial payment -> partially_paid with balance", async () => {
    const res = await req("POST", `/billing/invoices/${ctx.invoiceId}/payments`, {
      token: ctx.ownerToken,
      body: paymentBody,
    });
    expectStatus(res, 201, "record payment");
    assert(res.body?.payment?.id, `payment missing: ${snippet(res.body)}`);
    assert(res.body?.invoice?.status === "partially_paid", `status: ${snippet(res.body)}`);
    assert(res.body.invoice.paidMinor === 40_000, `paidMinor: ${res.body.invoice.paidMinor}`);
    assert(res.body.invoice.balanceDueMinor === 60_000, `balance: ${res.body.invoice.balanceDueMinor}`);
    ctx.paymentId = res.body.payment.id;
  });

  await step("payment idempotent replay (no double charge)", async () => {
    const res = await req("POST", `/billing/invoices/${ctx.invoiceId}/payments`, {
      token: ctx.ownerToken,
      body: paymentBody,
    });
    expectStatus(res, [200, 201], "payment replay");
    assert(res.body?.payment?.id === ctx.paymentId, "replay payment id mismatch");
    assert(res.body?.idempotentReplay === true, `idempotentReplay: ${snippet(res.body)}`);
    assert(res.body?.invoice?.paidMinor === 40_000, "paidMinor changed on replay");
  });

  await step("receipt data", async () => {
    const res = await req("GET", `/billing/invoices/${ctx.invoiceId}/receipt`, {
      token: ctx.ownerToken,
    });
    expectStatus(res, 200, "receipt");
    assert(res.body?.invoice?.invoiceNumber === ctx.invoiceNumber, "receipt number mismatch");
    assert(res.body.invoice.paidMinor === 40_000, "receipt paidMinor mismatch");
    assert(res.body.invoice.balanceDueMinor === 60_000, "receipt balance mismatch");
    assert(res.body?.payments?.length === 1, "receipt payments missing");
  });

  await step("dashboard endpoint", async () => {
    const qs = new URLSearchParams({ facilityId: ctx.facilityId });
    const res = await req("GET", `/dashboard?${qs}`, { token: ctx.ownerToken });
    expectStatus(res, 200, "GET /dashboard");
    assert(res.body?.facilityId === ctx.facilityId, "dashboard facility mismatch");
    assert(typeof res.body?.appointments?.total === "number", "dashboard appointments missing");
    assert(
      res.body?.revenue?.grossCollectedMinor >= 40_000,
      `dashboard revenue: ${snippet(res.body?.revenue)}`,
    );
    assert(
      res.body?.outstandingBalanceMinor >= 60_000,
      `dashboard outstanding: ${res.body?.outstandingBalanceMinor}`,
    );
    return `collected ${res.body.revenue.grossCollectedMinor}, outstanding ${res.body.outstandingBalanceMinor}`;
  });

  await step("notifications list (payment receipt queued)", async () => {
    const qs = new URLSearchParams({ facilityId: ctx.facilityId, pageSize: "50" });
    const res = await req("GET", `/notifications?${qs}`, { token: ctx.ownerToken });
    expectStatus(res, 200, "GET /notifications");
    assert(Array.isArray(res.body?.items), `items missing: ${snippet(res.body)}`);
    assert(res.body.total >= 1, `expected >=1 notification, got ${res.body.total}`);
    const templates = res.body.items.map((n) => n.templateCode);
    assert(
      templates.includes("payment_receipt") || templates.includes("appointment_reminder"),
      `unexpected templates: ${templates.join(",")}`,
    );
    return `${res.body.total} notification(s): ${[...new Set(templates)].join(", ")}`;
  });
}

main()
  .catch((error) => {
    failed += 1;
    failures.push(`setup: ${error.message}`);
    console.log(`FAIL setup — ${error.message}`);
  })
  .finally(async () => {
    await stopServer();
    const total = passed + failed;
    console.log(`\nE2E ${passed}/${total} PASS`);
    if (failures.length > 0) {
      console.log("Failures:");
      for (const failure of failures) console.log(`  - ${failure}`);
      console.log(`\n--- last server log ---\n${serverLog.slice(-3000)}`);
    }
    process.exit(failed === 0 ? 0 : 1);
  });
