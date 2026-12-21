# ClinicFlow performance check (Phase 10)

PRD target: standard API p95 < 500 ms under agreed load; queue
sync < 2 s; patient search < 2 s. Script: `npm run perf:test`
(`scripts/perf-test.mjs`), memory-mode API on this dev machine
(shared CPU), demo clinic + 50 patients. **Local numbers only** —
re-run against staging with PostgreSQL + TLS before pilot.

## Measured 20 Dec 2026

Concurrency 10, 100 requests per endpoint (login 24):

| Endpoint | p50 | p95 | max | Throughput | p95 < 500 ms |
|---|---:|---:|---:|---:|:---:|
| GET /health | 5.8 ms | 9.0 ms | 14.2 ms | 1,613 req/s | PASS |
| POST /auth/login | 679 ms | 1,587 ms | 1,604 ms | 11 req/s | **FAIL under concurrency** |
| GET /patients?query=Perf | 8.0 ms | 45.7 ms | 52.2 ms | 746 req/s | PASS |
| GET /dashboard | 11.8 ms | 37.0 ms | 43.4 ms | 535 req/s | PASS |

Sequential (concurrency 1): login p50 85.9 ms, p95 124.6 ms —
PASS. All other endpoints p95 ≤ 12 ms.

## Interpretation

Login is Argon2id-bound by design (OWASP parameters, WASM
implementation, single-threaded per request). One login ≈ 86 ms
of CPU; ten simultaneous logins queue on shared CPU and p95
exceeds 500 ms on this small machine. This is a capacity fact,
not a bug to fix by weakening password hashing.

Mitigations before a large concurrent-login load, in order:
run multiple API instances behind the reverse proxy (also needs
the Redis rate-limiter/WebSocket fan-out), move Argon2 to a
worker-thread pool, or use a native Argon2 binding. Normal clinic
load (a handful of staff signing in at shift start) is far below
the saturation point; the rate limiter also caps credential
spray. Re-measure on the pilot host and record numbers here.
