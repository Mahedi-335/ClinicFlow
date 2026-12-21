#!/usr/bin/env bash
# One-command local startup: infra (PostgreSQL, Redis, object storage)
# plus the API. The Flutter app runs separately on a phone/emulator:
#   cd apps/mobile && flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000/api/v1
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v docker >/dev/null 2>&1; then
  echo "Docker is not installed or not on PATH." >&2
  echo "Install Docker, then re-run: npm run start:local" >&2
  echo "API-only alternative: npm run build && npm run start:api" >&2
  exit 1
fi

if [ ! -f .env ]; then
  cp .env.example .env
  echo "Created .env from .env.example (local development values only)."
fi

docker compose -f infra/docker/compose.yaml --env-file .env up -d
npm run build
echo "Starting ClinicFlow API on http://localhost:${PORT:-3000}/api/v1"
exec node services/api/dist/main.js
