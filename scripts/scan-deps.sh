#!/usr/bin/env bash
# ClinicFlow dependency vulnerability scan (Phase 10).
# Runs npm audit (fails on high/critical) + npm outdated, and
# flutter pub outdated when Flutter is available. If the npm
# registry audit endpoint is unreachable/blocked, that is reported
# loudly and the script exits 2 (scan not performed) instead of
# pretending clean. Record results in docs/security-review.md.
set -uo pipefail
cd "$(dirname "$0")/.."

echo "== npm audit (high+ fails) =="
audit_out="$(npm audit --audit-level=high 2>&1)"
audit_status=$?
echo "$audit_out" | tail -20
if echo "$audit_out" | grep -qi "audit endpoint returned an error\|403 Forbidden\|policy_denied"; then
  echo "SCAN NOT PERFORMED: npm audit endpoint blocked/unreachable in this environment."
  echo "Re-run on a machine with registry access before pilot release."
  scan_blocked=1
elif [ $audit_status -ne 0 ]; then
  echo "npm audit found high/critical vulnerabilities (see above)."
  scan_blocked=0
else
  scan_blocked=0
fi

echo
echo "== npm outdated =="
npm outdated || true

echo
echo "== flutter pub outdated =="
FLUTTER_BIN="${FLUTTER_BIN:-flutter}"
if command -v "$FLUTTER_BIN" >/dev/null 2>&1; then
  (cd apps/mobile && "$FLUTTER_BIN" pub outdated) || true
else
  echo "flutter not on PATH; set FLUTTER_BIN to run the Dart dependency check"
fi

if [ "${scan_blocked:-0}" = "1" ]; then
  exit 2
fi
exit $audit_status
