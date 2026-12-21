#!/usr/bin/env node
/**
 * ClinicFlow restore drill (Phase 10).
 *
 * Two modes:
 * 1. Real mode: if DATABASE_URL points at a drill database AND
 *    pg_dump/pg_restore exist, runs scripts/backup-db.sh +
 *    scripts/restore-db.sh against a scratch database and times it.
 *    Set DRILL_DATABASE_URL for the scratch target.
 * 2. Local mode (default here, no PostgreSQL binaries): spawns the
 *    API in memory mode, seeds demo patients, exports them through
 *    the API, encrypts the export with openssl, kills the server,
 *    spawns a fresh empty API, decrypts + re-imports, and verifies
 *    counts. This proves the export/encrypt/restore/verify loop and
 *    measures timings; it is NOT a production PostgreSQL restore.
 *    The production drill procedure is in docs/backup-restore.md.
 *
 * Prints a JSON summary with measured RTO (restore duration) and
 * the RPO implied by the backup age. Record results in
 * docs/restore-drill.md after each real drill.
 */
import { spawn, spawnSync } from "node:child_process";
import { createServer } from "node:net";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..");
const apiEntry = join(repoRoot, "services", "api", "dist", "main.js");
const startedAt = new Date();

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
  const port = await freePort();
  const env = { ...process.env };
  delete env.DATABASE_URL;
  Object.assign(env, {
    PORT: String(port),
    NODE_ENV: "development",
    AUTH_STORE: "memory",
    DOCUMENT_STORAGE: "memory",
  });
  const child = spawn(process.execPath, [apiEntry], {
    cwd: repoRoot,
    env,
    stdio: ["ignore", "pipe", "pipe"],
  });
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
  const res = await fetch(`${base}${path}`, {
    method,
    headers: {
      ...(body !== undefined ? { "content-type": "application/json" } : {}),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let parsed = null;
  try {
    parsed = JSON.parse(text);
  } catch {
    /* keep null */
  }
  return { status: res.status, body: parsed };
}

async function registerClinic(base, slug) {
  const res = await req(base, "POST", "/auth/register-organization", {
    body: {
      organizationName: "Drill Clinic (demo)",
      organizationSlug: slug,
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Drill Owner",
      ownerEmail: "owner@drill.example.com",
      ownerPassword: "drill-owner-password-1",
      facility: { name: "Drill Chamber", code: "MAIN", type: "single_doctor_chamber" },
    },
  });
  if (res.status !== 201) throw new Error(`register failed: ${res.status}`);
  return res.body.accessToken;
}

async function localDrill() {
  const slug = `drill-${Date.now().toString(36)}`;
  const patientCount = 25;
  const work = mkdtempSync(join(tmpdir(), "clinicflow-drill-"));
  const passphraseFile = join(work, "passphrase.txt");
  writeFileSync(passphraseFile, `drill-${Date.now()}-passphrase`, { mode: 0o600 });

  // --- source instance: seed + export -------------------------------
  const source = await startApi();
  let exported;
  const exportStart = Date.now();
  try {
    const token = await registerClinic(source.base, slug);
    for (let i = 1; i <= patientCount; i += 1) {
      const res = await req(source.base, "POST", "/patients", {
        token,
        body: {
          fullName: `Drill Patient ${String(i).padStart(2, "0")}`,
          dateOfBirth: "1990-01-01",
          sex: i % 2 ? "female" : "male",
          phone: `+8801700000${String(i).padStart(3, "0")}`,
          city: "Dhaka",
        },
      });
      if (res.status !== 201) throw new Error(`seed patient ${i}: ${res.status}`);
    }
    const list = await req(source.base, "GET", "/patients?query=Drill&page=1&pageSize=100", {
      token,
    });
    exported = list.body.items;
    if (!Array.isArray(exported) || exported.length !== patientCount) {
      throw new Error(`export count mismatch: ${exported?.length}`);
    }
  } finally {
    source.child.kill("SIGTERM");
  }
  const exportMs = Date.now() - exportStart;
  const backupTakenAt = new Date();

  // --- encrypt the export (same openssl settings as backup-db.sh) ---
  const plainFile = join(work, "export.json");
  const encFile = join(work, "export.json.enc");
  writeFileSync(plainFile, JSON.stringify({ slug, patients: exported }, null, 2));
  const enc = spawnSync(
    "openssl",
    ["enc", "-aes-256-cbc", "-salt", "-pbkdf2", "-iter", "200000",
     "-in", plainFile, "-out", encFile, "-pass", `file:${passphraseFile}`],
    { encoding: "utf8" },
  );
  if (enc.status !== 0) throw new Error(`openssl encrypt failed: ${enc.stderr}`);

  // --- restore into a fresh empty instance ---------------------------
  const restoreStart = Date.now();
  const decFile = join(work, "restored.json");
  const dec = spawnSync(
    "openssl",
    ["enc", "-d", "-aes-256-cbc", "-pbkdf2", "-iter", "200000",
     "-in", encFile, "-out", decFile, "-pass", `file:${passphraseFile}`],
    { encoding: "utf8" },
  );
  if (dec.status !== 0) throw new Error(`openssl decrypt failed: ${dec.stderr}`);
  const restored = JSON.parse(readFileSync(decFile, "utf8"));

  const target = await startApi();
  let verified = 0;
  try {
    const token = await registerClinic(target.base, slug);
    for (const patient of restored.patients) {
      const res = await req(target.base, "POST", "/patients", {
        token,
        body: {
          fullName: patient.fullName,
          dateOfBirth: patient.dateOfBirth,
          sex: patient.sex,
          phone: patient.phone,
          city: patient.city ?? undefined,
          confirmDuplicate: true,
        },
      });
      if (res.status === 201) verified += 1;
    }
    const list = await req(target.base, "GET", "/patients?query=Drill&page=1&pageSize=100", {
      token,
    });
    if (list.body.items.length !== patientCount) {
      throw new Error(`restored count mismatch: ${list.body.items.length}`);
    }
  } finally {
    target.child.kill("SIGTERM");
  }
  const restoreMs = Date.now() - restoreStart;

  return {
    mode: "local-api-export-import (no PostgreSQL binaries on this machine)",
    startedAt: startedAt.toISOString(),
    backupTakenAt: backupTakenAt.toISOString(),
    patientsExported: exported.length,
    patientsRestored: verified,
    exportMs,
    restoreMs,
    rtoSeconds: Math.round(restoreMs / 100) / 10,
    rpoNote:
      "RPO equals backup age at disaster time; with nightly backups RPO <= 24h, " +
      "with hourly backups RPO <= 1h. This drill's backup was seconds old.",
    encryption: "openssl aes-256-cbc pbkdf2 (same settings as scripts/backup-db.sh)",
    result: verified === patientCount ? "PASS" : "FAIL",
  };
}

function realDrill() {
  const drillUrl = process.env.DRILL_DATABASE_URL;
  const hasPgDump = spawnSync("which", ["pg_dump"]).status === 0;
  if (!drillUrl || !hasPgDump) return null;
  const work = mkdtempSync(join(tmpdir(), "clinicflow-pg-drill-"));
  const backupStart = Date.now();
  const backup = spawnSync("bash", [join(repoRoot, "scripts", "backup-db.sh")], {
    env: {
      ...process.env,
      BACKUP_DIR: work,
      BACKUP_ALLOW_PLAINTEXT: process.env.BACKUP_ENCRYPTION ? undefined : "1",
    },
    encoding: "utf8",
  });
  if (backup.status !== 0) throw new Error(`backup failed: ${backup.stderr}`);
  const backupMs = Date.now() - backupStart;
  const file = backup.stdout.match(/backup written: (\S+)/)?.[1];
  if (!file) throw new Error(`could not parse backup path: ${backup.stdout}`);
  const restoreStart = Date.now();
  const restore = spawnSync("bash", [join(repoRoot, "scripts", "restore-db.sh"), file], {
    env: { ...process.env, DATABASE_URL: drillUrl },
    encoding: "utf8",
  });
  if (restore.status !== 0) throw new Error(`restore failed: ${restore.stderr}`);
  const restoreMs = Date.now() - restoreStart;
  return {
    mode: "real pg_dump/pg_restore into DRILL_DATABASE_URL",
    startedAt: startedAt.toISOString(),
    backupFile: file,
    backupMs,
    restoreMs,
    rtoSeconds: Math.round(restoreMs / 100) / 10,
    result: "PASS",
  };
}

const summary = realDrill() ?? (await localDrill());
console.log(JSON.stringify(summary, null, 2));
if (summary.result !== "PASS") process.exit(1);
