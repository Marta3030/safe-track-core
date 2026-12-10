#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="${SCRIPT_DIR}/.."

if [[ -z "${DATABASE_URL:-}" ]]; then
  echo "Error: DATABASE_URL must point to an ephemeral PostgreSQL database for CI." >&2
  exit 1
fi

unset PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE PGSSLMODE
PSQL=(psql -v ON_ERROR_STOP=1 --quiet "${DATABASE_URL}")

echo "==> Bootstrapping Supabase stubs on ephemeral database"
"${PSQL[@]}" -f "${ROOT_DIR}/supabase/tests/ci_bootstrap.sql"

echo "==> Applying base migrations (supabase/migrations)"
shopt -s nullglob
for f in "${ROOT_DIR}"/supabase/migrations/*.sql; do
  echo "  -> $(basename "${f}")"
  "${PSQL[@]}" -f "${f}"
done

echo "==> Applying Drizzle migrations (drizzle/migrations)"
for f in "${ROOT_DIR}"/drizzle/migrations/*.sql; do
  echo "  -> $(basename "${f}")"
  "${PSQL[@]}" -f "${f}"
done

echo "==> Running structural RLS check across all public tables"
"${PSQL[@]}" -f "${ROOT_DIR}/supabase/tests/rls_structure_check.sql"

echo "==> Running 28 cross-organization + 15 escalation + 50 inactive-user + 8 Storage inactive-user + 16 Storage cross-organization + 24 Storage active-user RLS checks"
"${SCRIPT_DIR}/test-rls.sh"