#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SQL_FILE="${SCRIPT_DIR}/../supabase/tests/rls_cross_org.sql"

if [[ ! -f "${SQL_FILE}" ]]; then
  echo "Error: test file not found at ${SQL_FILE}" >&2
  exit 1
fi

PSQL_ARGS=(-v ON_ERROR_STOP=1 --quiet)
if [[ -n "${DATABASE_URL:-}" ]]; then
  unset PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE PGSSLMODE
  PSQL_ARGS+=("${DATABASE_URL}")
fi

if ! psql "${PSQL_ARGS[@]}" -c "BEGIN; SET LOCAL ROLE authenticated; ROLLBACK;" >/dev/null 2>&1; then
  echo "Error: current DB role cannot execute SET LOCAL ROLE authenticated." >&2
  echo "Set DATABASE_URL to a privileged Postgres connection (e.g. local Supabase or CI postgres role) and re-run." >&2
  exit 2
fi

psql "${PSQL_ARGS[@]}" -f "${SQL_FILE}"
echo "All cross-organization RLS tests passed (transaction rolled back)."