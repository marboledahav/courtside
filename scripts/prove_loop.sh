#!/usr/bin/env bash
# Prove the core product loop against the local Supabase db.
# Requires `supabase start` to be running.
set -euo pipefail
cd "$(dirname "$0")/.."

DB_URL="postgresql://postgres:postgres@127.0.0.1:54322/postgres"

if command -v psql >/dev/null 2>&1; then
  PSQL=psql
elif [ -x /opt/homebrew/opt/libpq/bin/psql ]; then
  PSQL=/opt/homebrew/opt/libpq/bin/psql
else
  echo "psql not found — brew install libpq" >&2
  exit 1
fi

"$PSQL" "$DB_URL" -v ON_ERROR_STOP=1 -q -f scripts/prove_loop.sql
