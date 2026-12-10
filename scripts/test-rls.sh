#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SQL_FILE="${SCRIPT_DIR}/../supabase/tests/rls_cross_org.sql"
AUTHZ_SQL_FILE="${SCRIPT_DIR}/../supabase/tests/rls_authz_escalation.sql"
INACTIVE_SQL_FILE="${SCRIPT_DIR}/../supabase/tests/rls_authz_inactive_user.sql"
STORAGE_SQL_FILE="${SCRIPT_DIR}/../supabase/tests/rls_storage_inactive_user.sql"
STORAGE_CROSS_ORG_SQL_FILE="${SCRIPT_DIR}/../supabase/tests/rls_storage_cross_org.sql"
STORAGE_ACTIVE_SQL_FILE="${SCRIPT_DIR}/../supabase/tests/rls_storage_active_user.sql"

if [[ ! -f "${SQL_FILE}" || ! -f "${AUTHZ_SQL_FILE}" || ! -f "${INACTIVE_SQL_FILE}" || ! -f "${STORAGE_SQL_FILE}" || ! -f "${STORAGE_CROSS_ORG_SQL_FILE}" || ! -f "${STORAGE_ACTIVE_SQL_FILE}" ]]; then
  echo "Error: RLS test file(s) not found under supabase/tests/" >&2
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
psql "${PSQL_ARGS[@]}" -f "${AUTHZ_SQL_FILE}"
psql "${PSQL_ARGS[@]}" -f "${INACTIVE_SQL_FILE}"
psql "${PSQL_ARGS[@]}" -f "${STORAGE_SQL_FILE}"
psql "${PSQL_ARGS[@]}" -f "${STORAGE_CROSS_ORG_SQL_FILE}"
psql "${PSQL_ARGS[@]}" -f "${STORAGE_ACTIVE_SQL_FILE}"
echo "All cross-organization, role/membership, inactive-user, and Storage RLS tests passed (transactions rolled back)."