<div align="center">

# 🏥 ClinicFlow

### Your clinic, in calm control.

**A multi-tenant clinic management platform** — one Flutter Android app for
doctors, receptionists, nurses, billing and administrators, backed by a
secure NestJS API with PostgreSQL tenant isolation.

From patient registration and serial/queue tokens to consultation,
prescriptions, diagnostics, billing and reports — the full clinic day,
in one simple, clean app. English + বাংলা.

[![Flutter](https://img.shields.io/badge/Flutter-3.44.6-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.x-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![NestJS](https://img.shields.io/badge/NestJS-11-E0234E?logo=nestjs&logoColor=white)](https://nestjs.com)
[![TypeScript](https://img.shields.io/badge/TypeScript-5.9-3178C6?logo=typescript&logoColor=white)](https://www.typescriptlang.org)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org)
[![CI](https://img.shields.io/badge/CI-GitHub%20Actions-2088FF?logo=githubactions&logoColor=white)](https://github.com/Mahedi-335/ClinicFlow/actions)
[![License](https://img.shields.io/badge/License-Proprietary-red)](#-license)

<img src="docs/app-screenshots/readme-dashboard.png" width="270" alt="ClinicFlow dashboard — now serving, waiting, next token" />
&nbsp;
<img src="docs/app-screenshots/readme-login.png" width="270" alt="ClinicFlow simple sign in" />
&nbsp;
<img src="docs/app-screenshots/readme-queue.png" width="270" alt="ClinicFlow live queue" />

*Demo data shown. No real patient data anywhere in this repository.*

</div>

---

## 📑 Table of contents

- [Why ClinicFlow](#-why-clinicflow)
- [Screenshots](#-screenshots)
- [Features by role](#-features-by-role)
- [Architecture](#-architecture)
- [Tech stack](#-tech-stack)
- [Repository structure](#-repository-structure)
- [Quick start](#-quick-start)
- [Configuration](#-configuration)
- [Testing & CI](#-testing--ci)
- [Security & tenant isolation](#-security--tenant-isolation)
- [Documentation](#-documentation)
- [Roadmap & honest open items](#-roadmap--honest-open-items)
- [Development workflow](#-development-workflow)
- [License](#-license)
- [Author](#-author)

---

## ✨ Why ClinicFlow

Built for real clinics — from a single-doctor chamber to a multi-branch
polyclinic — where the day runs on serial tokens, paper prescriptions and
phone-booked appointments, and the software has to be **simple enough for
non-technical staff** and **strict enough for patient data**.

- 🎯 **One app, every role** — navigation and actions are filtered by the
  signed-in user's server permissions, not by hiding buttons.
- 🔐 **Tenant isolation in the database** — every clinic's data is separated
  by composite foreign keys *and* forced PostgreSQL Row-Level Security.
- ⚡ **Live queue** — WebSocket sync for staff and a privacy-safe
  waiting-room display (tokens only, never patient names).
- 🧾 **Money you can trust** — server-calculated invoices in integer minor
  units, idempotent payments, different-user refund approval.
- 🩺 **Clinical safety by design** — signed notes/prescriptions are never
  overwritten, allergy warnings need explicit confirmation, and there is
  **no autonomous diagnosis, treatment or prescription approval**.
- 🌐 **English + বাংলা** — live language toggle across navigation, titles
  and key actions.
- 📴 **Works on unstable networks** — offline cache, drafts that survive
  restart, and safe queued check-in/payment with idempotency keys.

---

## 📸 Screenshots

| Dashboard | Patient profile | Live queue | Prescription |
|---|---|---|---|
| <img src="docs/app-screenshots/readme-dashboard.png" width="200" alt="Dashboard" /> | <img src="docs/app-screenshots/readme-patient-profile.png" width="200" alt="Patient profile timeline and documents" /> | <img src="docs/app-screenshots/readme-queue.png" width="200" alt="Live queue" /> | <img src="docs/app-screenshots/readme-prescription.png" width="200" alt="Prescription builder" /> |
| Now serving, waiting, next token | Timeline + documents | Call next, recall, skip | Dose visuals, allergy warning |

| Sign in | Diagnostics | Reports | Data export |
|---|---|---|---|
| <img src="docs/app-screenshots/readme-login.png" width="200" alt="Simple sign in" /> | <img src="docs/app-screenshots/readme-diagnostics.png" width="200" alt="Diagnostics pipeline" /> | <img src="docs/app-screenshots/readme-reports.png" width="200" alt="Live reports" /> | <img src="docs/app-screenshots/readme-data-export.png" width="200" alt="Data export approval" /> |
| Simple and clean | Order → result → authorize | Revenue, no-show, workload | Different-user approval |

Full contact sheet: [`docs/app-screenshots/contact-sheet-v4.png`](docs/app-screenshots/contact-sheet-v4.png)

---

## 👥 Features by role

Roles are enforced **on the backend** (deny-by-default guard,
facility-scoped grants). The app only shows what your role may do.

| Role | What they do in ClinicFlow |
|---|---|
| 🩺 **Doctor** | Call next patient, doctor workspace (history, allergies, vitals + BMI), draft/sign/amend notes, prescription builder with allergy confirmation, order diagnostics, follow-up |
| 🛎️ **Receptionist** | Register patients (duplicate warning, never auto-merge), book/walk-in appointments, check-in with atomic token, run the live queue — **never sees clinical notes** |
| 💉 **Nurse** | Vitals and clinical support, patient clinical summary |
| 🧾 **Billing officer** | Service catalog, invoices, partial payments (cash/card/bank/mobile banking), receipts, refund requests — **never sees clinical notes or results** |
| 🔬 **Diagnostic technician / lab reviewer** | Collect/process specimens, enter results; authorization must be a **different user** than the enterer |
| 🛠️ **Clinic administrator** | Dashboard, live reports, staff invites/roles/suspend, practitioners & availability, departments/rooms, catalogs, refund approval, facility switcher |
| 👑 **Organization owner** | Everything above plus organization setup, modules, audit log, data-export approval; last-owner protection built in |
| 🔍 **Auditor** | Audit log search with secret stripping |

### Core modules

- **Patients** — sequential patient numbers (`P-000001`), indexed search
  (name/phone/number/identifier), duplicate warning, profile timeline,
  allergies/conditions/history behind restricted-field checks, private
  documents with signed short-lived download URLs + access logs,
  notification preferences.
- **Appointments & queue** — facility-local slots converted to UTC,
  conflict/capacity/leave rejection with audited overrides, idempotent
  booking, walk-ins, reschedule/cancel/no-show history, atomic tokens,
  priority call-next, recall/skip/serving/complete, reminder scheduling.
- **Consultation & prescription** — encounter from appointment or serving
  token, vitals with server-computed BMI, versioned signed notes,
  structured prescription items (`1+0+1` frequency), sequential
  `RX-000001` numbers, share/copy summary.
- **Diagnostics** — catalog, orders, specimen flow, result flags
  (normal/high/low/critical), different-user authorization, critical-result
  alerts.
- **Billing** — server-calculated totals, per-line tax, double-billing
  source links, sequential `INV-000001`, overpayment rejection,
  adjustments, refund approval, receipt share.
- **Reports & exports** — revenue/no-show/workload/queue-wait, async
  CSV/JSON export jobs, approval-gated data export bundles.
- **Notifications** — in-app centre with unread/mark-read/retry,
  appointment reminders, per-patient channel opt-out, webhook adapter.
- **Administration** — staff, practitioners, credentials with expiry,
  departments/rooms, services & tests catalogs, audit viewer.

---

## 🏗️ Architecture

```mermaid
flowchart TB
    subgraph Phone["📱 Flutter Android app (only client)"]
        UI["Role shell · simple clean UI<br/>EN / বাংলা"]
        Sess["Secure session<br/>token rotation"]
        Off["Offline cache + drafts<br/>queued check-in / payment"]
    end

    subgraph API["⚙️ NestJS API (TypeScript)"]
        Guard["Deny-by-default guard<br/>permission + facility scope"]
        Mod["Auth · Patients · Scheduling<br/>Consultation · Diagnostics<br/>Billing · Reports · Audit"]
        WS["WebSocket queue gateway<br/>staff / display audiences"]
        Worker["Notification worker<br/>reminders · results · receipts"]
    end

    subgraph Data["🗄️ Data layer"]
        PG[("PostgreSQL 16<br/>Drizzle ORM · forced RLS<br/>composite tenant FKs")]
        Obj[("S3-compatible storage<br/>private patient documents<br/>signed URLs")]
        Redis[("Redis<br/>local infra / fan-out seam")]
    end

    UI -->|"REST /api/v1 · Bearer JWT"| Guard
    Sess --> Guard
    UI <-->|"queue.updated events"| WS
    Guard --> Mod
    Mod --> PG
    Mod --> Obj
    Worker --> PG
    WS -.-> Redis
```

**Design rules that never bend**

1. Tenant context comes from authenticated membership — never from a
   client-supplied organization id.
2. Backend permission checks on every protected route; hiding a button
   is never security.
3. Signed clinical records are amended as new versions, never edited.
4. Money is integer minor units; the server calculates every total.
5. One feature, one owner screen in the app.

---

## 🧰 Tech stack

| Layer | Technology |
|---|---|
| 📱 Mobile app | Flutter 3.44.6 · Dart · GetX · Material 3 |
| 🔐 App security | `flutter_secure_storage` · refresh-token rotation |
| ⚡ Realtime | WebSocket (`web_socket_channel` ↔ `ws` gateway) |
| ⚙️ API | NestJS 11 · TypeScript 5.9 · Zod validation · Swagger/OpenAPI |
| 🗄️ Database | PostgreSQL 16 · Drizzle ORM · Row-Level Security |
| 📦 Object storage | S3-compatible (MinIO locally) · signed URLs |
| 🧪 Tests | Vitest (API/shared) · Flutter test (widget/integration) |
| 🔁 CI | GitHub Actions — API job + Flutter job on every push |
| 🐳 Local infra | Docker Compose (PostgreSQL, Redis, MinIO) |

---

## 🗂️ Repository structure

```text
ClinicFlow/
├── apps/mobile/          Flutter Android application
│   └── lib/
│       ├── app/          theme, translations (EN/বাংলা)
│       ├── core/         api client, session, repositories, widgets
│       └── features/     dashboard, patients, appointments, queue,
│                         consultation, diagnostics, billing, more
├── services/api/         NestJS API, WebSocket gateway, workers
│   └── src/
│       ├── auth/         registration, login, MFA, RBAC guard
│       ├── clinic/       patients, scheduling, consultation,
│       │                 diagnostics, billing, reports, audit
│       └── db/           Drizzle schema + SQL migrations 0001–0008
├── packages/shared/      permission codes, role map, Zod schemas
├── docs/                 architecture, scope, phase plan, runbooks,
│                         OpenAPI contract, screenshots
├── infra/docker/         local PostgreSQL / Redis / MinIO compose
└── scripts/              seed, e2e proof, backup/restore, perf, worker
```

---

## 🚀 Quick start

### Prerequisites

- Node.js 20+ and npm
- Flutter SDK **3.44.6** (the version this repo is pinned/tested with)
- Docker with Compose — only for the PostgreSQL path
- An Android phone or emulator

### 1️⃣ Explore the demo (no backend needed)

```bash
git clone https://github.com/Mahedi-335/ClinicFlow.git
cd ClinicFlow/apps/mobile
flutter pub get
flutter run --dart-define=DEMO_MODE=true
```

Tap **Explore demo** on the sign-in screen. Demo data is clearly
labelled, role switching lives in **More → Settings**, and nothing
leaves the phone. You can also tap *Explore demo* from a live build —
demo sessions never touch live data.

### 2️⃣ Run the live API (no Docker, demo data)

```bash
# from repo root
npm install
npm run build
AUTH_STORE=memory DOCUMENT_STORAGE=memory PORT=3000 \
  node services/api/dist/main.js
# health:  http://localhost:3000/api/v1/health
# OpenAPI: http://localhost:3000/api/docs
```

Seed a demo clinic (owner, doctor, receptionist, nurse, patients):

```bash
PILOT_OWNER_PASSWORD='choose-a-password-10+' node scripts/seed-pilot.mjs
# login: organization demo-clinic · owner@demo.example.com
```

> ⚠️ Memory mode resets when the API restarts. It is for demos and
> phone testing only — real data needs PostgreSQL (below).

### 3️⃣ Run the app against the live API

```bash
cd apps/mobile
# Android emulator (10.0.2.2 = your PC):
flutter run
# Real phone on the same Wi-Fi:
flutter run --dart-define=API_BASE_URL=http://<PC-LAN-IP>:3000
# Real phone over USB cable:
adb reverse tcp:3000 tcp:3000
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:3000
```

First run: **Set up a new clinic** creates the organization + owner,
or sign in with the seeded demo clinic above.

### 4️⃣ PostgreSQL path (real data)

```bash
npm run infra:up        # PostgreSQL + Redis + MinIO
npm run db:migrate      # apply migrations 0001–0008
npm run db:seed         # system roles/permissions (idempotent)
npm run dev:api         # API with DATABASE_URL set
npm run test:integration
```

### Useful scripts

```bash
npm run check               # format, lint, typecheck, tests, build
npm run smoke:api           # boot API, verify /health + OpenAPI
node scripts/e2e-phase9.mjs # 48-check end-to-end API proof
npm run worker:notifications
npm run perf:test           # local p50/p95 vs PRD target
npm run restore:drill       # backup/restore drill with timings
bash scripts/backup-db.sh   # encrypted pg_dump (see docs)
```

---

## ⚙️ Configuration

Copy [`.env.example`](.env.example) to `.env` for local values. Example
values are throwaway local defaults — **never commit real secrets**
(`.env` is git-ignored).

| Variable | Purpose |
|---|---|
| `PORT` | API port (default `3000`) |
| `DATABASE_URL` | PostgreSQL connection (required in production) |
| `AUTH_STORE=memory` | In-memory demo auth (local only, refused in production) |
| `AUTH_JWT_SECRET` / `AUTH_ENCRYPTION_KEY` | Required in production; boot fails closed without strong values |
| `DOCUMENT_STORAGE` / `S3_*` | Patient document storage (memory locally, S3 in production) |
| `NOTIFICATION_WEBHOOK_URL` | Optional email/SMS/push webhook adapter |
| `CORS_ALLOWED_ORIGINS` | CORS allowlist (no grant by default) |
| `API_BASE_URL` (app) | `--dart-define` pointing the phone at your API |
| `DEMO_MODE=true` (app) | Labelled demo data, no backend |

Full list and production rules: [`docs/secrets.md`](docs/secrets.md),
[`docs/deployment-runbook.md`](docs/deployment-runbook.md).

---

## 🧪 Testing & CI

Every push runs both jobs in GitHub Actions; a phase is not done until
CI is green.

| Suite | Count | Command |
|---|---|---|
| Shared package (Vitest) | 5 passed | `npm test` |
| API (Vitest) | **115 passed**, 9 skipped¹ | `npm run check` |
| Flutter (widget + integration) | **201 passed**, 25 skipped² | `cd apps/mobile && flutter test` |
| API end-to-end proof | 48 checks | `node scripts/e2e-phase9.mjs` |

¹ Integration tests need a real `DATABASE_URL` (Docker PostgreSQL).
² Screenshot/golden renders, run locally at phone size.

```bash
npm run check                              # backend gate
cd apps/mobile && flutter analyze && flutter test
```

---

## 🛡️ Security & tenant isolation

- **Three walls per tenant:** `organization_id` (+ `facility_id`) on
  every tenant row, composite foreign keys
  `(organization_id, parent_id) → (organization_id, id)`, and forced
  Row-Level Security that fails closed without tenant context.
- **Auth:** Argon2id passwords, 15-minute JWT access tokens, rotating
  refresh tokens with reuse detection (whole family revoked), TOTP MFA,
  hashed reset/invite tokens, credential rate-limiting + lockout.
- **RBAC:** deny-by-default guard, facility-scoped grants, sensitive
  separations (receptionist/billing never read clinical data; result
  authorizer ≠ enterer; refund approver ≠ requester; last owner cannot
  be removed).
- **Hardening:** security headers, CORS allowlist, body-size limits,
  production fail-closed config, safe error responses, document
  magic-byte validation, append-only audit with secret stripping.
- **Backup:** encrypted `pg_dump` scripts, checksum-verified restore,
  recorded restore drill — see
  [`docs/backup-restore.md`](docs/backup-restore.md).
- **No real patient data** in development, tests, screenshots or seeds.
  **No autonomous diagnosis, treatment or prescription approval.**

Details: [`docs/security-review.md`](docs/security-review.md) ·
[`docs/database.md`](docs/database.md) · [`docs/auth.md`](docs/auth.md)

---

## 📚 Documentation

| Doc | What it covers |
|---|---|
| [`docs/phase-plan.md`](docs/phase-plan.md) | 138-item checklist — progress is counted here (128 checked) |
| [`docs/architecture-decisions.md`](docs/architecture-decisions.md) | Stack and architecture decisions |
| [`docs/product-scope.md`](docs/product-scope.md) | MVP scope and exclusions |
| [`docs/app-integration.md`](docs/app-integration.md) | App ↔ API wiring, phone run steps |
| [`docs/patients-practitioners.md`](docs/patients-practitioners.md) | Patients, practitioners, scheduling setup |
| [`docs/appointments-queue.md`](docs/appointments-queue.md) | Booking, tokens, live queue, WebSocket |
| [`docs/consultation-prescription-diagnostics.md`](docs/consultation-prescription-diagnostics.md) | Encounters, Rx, diagnostics |
| [`docs/billing-notifications-reports.md`](docs/billing-notifications-reports.md) | Billing, notifications, reports, audit |
| [`docs/openapi.json`](docs/openapi.json) | Exported OpenAPI contract (133 paths) |
| [`docs/deployment-runbook.md`](docs/deployment-runbook.md) | Deploy, rollback, release checklist |
| [`docs/performance.md`](docs/performance.md) | Measured local p50/p95 numbers |

---

## 🗺️ Roadmap & honest open items

Built and CI-green is not the same as production-ready. Open items,
tracked in [`docs/phase-plan.md`](docs/phase-plan.md):

- 📱 **Real-phone judgement** of the simple/clean UI on a physical device
- 🔔 **Push notifications** — needs a Firebase project
  (`google-services.json`) from the clinic owner; in-app centre is live,
  push is **not faked**
- ✉️ **Real email/SMS provider** — console/webhook adapters today
- 🕵️ **External penetration test** before any real patient data
- 🐳 **Docker Compose integration run** on a Docker machine
- 🌐 Web client, patient self-service portal, telemedicine — deliberately
  out of scope for now

---

## 🔀 Development workflow

```text
dev   ──●──●──●──●──●──●──►  daily work, one useful chunk per push
                              simple human commit message, CI green
main  ────────────────●────►  merged only on the owner's say-so
```

- Work happens on **`dev`**; `main` is the release branch.
- One chunk, one push, one simple commit line saying what was done.
- Wait for CI (API + Flutter jobs); fix red before the next chunk.
- UI rule: **simple and clean** — no repeated branded header, no
  clutter, content first, checked at real phone size before sending.

---

## 📄 License

**Proprietary — all rights reserved.**
Copyright © 2026 MD. Mahedi Hasan Hridoy.

This repository is private. No permission is granted to use, copy,
modify or distribute this software without the owner's written consent.

---

## 👨‍💻 Author

**MD. Mahedi Hasan Hridoy** — Android application developer
(Kotlin · Java · Jetpack Compose · Dart/Flutter)

GitHub: [@Mahedi-335](https://github.com/Mahedi-335)

<div align="center">

**ClinicFlow — your clinic, in calm control.** 🏥

</div>
