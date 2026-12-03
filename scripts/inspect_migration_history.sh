#!/usr/bin/env bash
set -euo pipefail

# Strictly read-only Supabase migration-history inspection.
#
# Required environment:
#   SUPABASE_DB_URL   PostgreSQL connection string (supplied by a GitHub Actions secret)
#
# The project reference is fixed and verified before any database connection.
# The connection string and all derived connection details are never printed.

readonly EXPECTED_PROJECT_REF="afzawruwlvwuqbzohqrj"

fail() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

if [ -z "${SUPABASE_DB_URL:-}" ]; then
  fail "SUPABASE_DB_URL is not set."
fi

if ! command -v python3 >/dev/null 2>&1; then
  fail "python3 is required for safe connection-string parsing; no tools were installed."
fi

# Parse and verify the connection string before any database connection.
# The Python helper emits only safe libpq export statements. It never prints
# the URL, host, username, password, or project reference.
pg_env="$(
  SUPABASE_DB_URL="$SUPABASE_DB_URL" \
  EXPECTED_PROJECT_REF="$EXPECTED_PROJECT_REF" \
  python3 - <<'PY'
import os
import re
import shlex
import sys
from urllib.parse import parse_qs, unquote, urlsplit

expected = os.environ.get("EXPECTED_PROJECT_REF", "").strip()
url = os.environ.get("SUPABASE_DB_URL", "")

if not url or not expected:
    sys.exit(2)

if not re.fullmatch(r"[a-z0-9]{20}", expected):
    sys.exit(3)

try:
    parsed = urlsplit(url)
    host = (parsed.hostname or "").lower()
    port = parsed.port or 5432
except Exception:
    sys.exit(3)

if parsed.scheme.lower() not in ("postgres", "postgresql"):
    sys.exit(3)

user = unquote(parsed.username or "")
password = unquote(parsed.password or "")
database = unquote(parsed.path.lstrip("/")) or "postgres"

if not host or not user or not password:
    sys.exit(3)

host_ref = None
user_ref = None

direct_match = re.fullmatch(r"db\.([a-z0-9]{20})\.supabase\.co", host)
if direct_match:
    host_ref = direct_match.group(1)
elif host.endswith(".pooler.supabase.com") or host.endswith(".pooler.supabase.co"):
    pass
else:
    sys.exit(3)

user_match = re.fullmatch(r"postgres\.([a-z0-9]{20})", user)
if user_match:
    user_ref = user_match.group(1)
elif user == "postgres":
    user_ref = None
else:
    sys.exit(3)

if host_ref and user_ref and host_ref != user_ref:
    sys.exit(3)

ref = host_ref or user_ref
if not ref:
    sys.exit(3)

if ref != expected:
    sys.exit(4)

query = parse_qs(parsed.query, keep_blank_values=True)
sslmode = "require"
if "sslmode" in query and query["sslmode"]:
    candidate = query["sslmode"][0].strip().lower()
    allowed = {"disable", "allow", "prefer", "require", "verify-ca", "verify-full"}
    if candidate not in allowed:
        sys.exit(3)
    sslmode = candidate


def quote(value: object) -> str:
    return shlex.quote(str(value))


print(f"export PGHOST={quote(host)}")
print(f"export PGPORT={quote(port)}")
print(f"export PGDATABASE={quote(database)}")
print(f"export PGUSER={quote(user)}")
print(f"export PGPASSWORD={quote(password)}")
print(f"export PGSSLMODE={quote(sslmode)}")
PY
)" || {
  status=$?
  case "$status" in
    2)
      message="Required environment variable is missing."
      ;;
    3)
      message="Connection string is ambiguous or unsupported; refusing to connect."
      ;;
    4)
      message="Connection string project reference does not match the expected project; refusing to connect."
      ;;
    *)
      message="Connection string validation failed; refusing to connect."
      ;;
  esac
  printf 'ERROR: %s\n' "$message" >&2
  exit "$status"
}

# The URL is no longer needed after parsing.
unset SUPABASE_DB_URL

# Apply only parsed libpq variables; the URL itself is never passed to psql.
eval "$pg_env"
unset pg_env

unset PGSERVICE PGSERVICEFILE PGHOSTADDR PGPASSFILE 2>/dev/null || true

if [ -z "${PGPASSWORD:-}" ]; then
  fail "No database password was parsed from the connection string; refusing to connect."
fi

run_psql_readonly() {
  local sql="$1"

  PGOPTIONS="-c default_transaction_read_only=on -c statement_timeout=30000" \
    PGCONNECT_TIMEOUT=10 \
    PGAPPNAME="migration-history-inspection" \
    psql -X -q -w -v ON_ERROR_STOP=1 -A -t -F '|' -c "$sql" 2>/dev/null
}

status_sql="
BEGIN READ ONLY;
SELECT
  EXISTS (
    SELECT 1
    FROM pg_catalog.pg_namespace
    WHERE nspname = 'supabase_migrations'
  ) AS schema_exists,
  EXISTS (
    SELECT 1
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'supabase_migrations'
      AND c.relname = 'schema_migrations'
      AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
  ) AS table_exists,
  COALESCE((
    SELECT pg_catalog.has_schema_privilege(current_user, n.oid, 'USAGE')
    FROM pg_catalog.pg_namespace n
    WHERE n.nspname = 'supabase_migrations'
  ), false) AS schema_usage,
  COALESCE((
    SELECT pg_catalog.has_table_privilege(c.oid, 'SELECT')
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'supabase_migrations'
      AND c.relname = 'schema_migrations'
  ), false) AS table_select,
  COALESCE((
    SELECT true
    FROM pg_catalog.pg_attribute a
    JOIN pg_catalog.pg_class c ON c.oid = a.attrelid
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'supabase_migrations'
      AND c.relname = 'schema_migrations'
      AND a.attname = 'version'
      AND a.attnum > 0
      AND NOT a.attisdropped
    LIMIT 1
  ), false) AS version_column_exists;
COMMIT;
"

if ! status_raw="$(run_psql_readonly "$status_sql")"; then
  report="$(cat <<EOF
## Supabase Migration History Inspection

- Project reference verified: yes ($EXPECTED_PROJECT_REF)
- Read-only transaction: enforced
- Database status query: failed
- Details: suppressed to avoid exposing connection data

No writes were performed. Secret and connection details were not printed.
EOF
)"
  printf '%s\n' "$report"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '%s\n' "$report" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 5
fi

status_line="$(printf '%s\n' "$status_raw" | grep -E '^[tf][|][tf][|][tf][|][tf][|][tf]$' | tail -n 1)"

if [ -z "$status_line" ]; then
  fail "Unexpected status query result; aborting without further queries."
fi

IFS='|' read -r schema_exists table_exists schema_usage table_select version_column_exists <<< "$status_line"

for value in "$schema_exists" "$table_exists" "$schema_usage" "$table_select" "$version_column_exists"; do
  case "$value" in
    t|f)
      ;;
    *)
      fail "Unexpected status query result; aborting without further queries."
      ;;
  esac
done

human() {
  case "$1" in
    t) printf 'yes' ;;
    f) printf 'no' ;;
    *) printf 'unknown' ;;
  esac
}

schema_exists_human="$(human "$schema_exists")"
table_exists_human="$(human "$table_exists")"
schema_usage_human="$(human "$schema_usage")"
table_select_human="$(human "$table_select")"
version_column_exists_human="$(human "$version_column_exists")"

versions=""
versions_status="not_found"

if [ "$table_exists" = "t" ]; then
  if [ "$schema_usage" != "t" ]; then
    versions_status="blocked_schema_privilege"
  elif [ "$table_select" != "t" ]; then
    versions_status="blocked_table_privilege"
  elif [ "$version_column_exists" != "t" ]; then
    versions_status="blocked_missing_version_column"
  else
    versions_sql="
BEGIN READ ONLY;
SELECT version
FROM supabase_migrations.schema_migrations
ORDER BY version;
COMMIT;
"

    if versions_raw="$(run_psql_readonly "$versions_sql")"; then
      versions_status="listed"
      if [ -n "$versions_raw" ]; then
        versions="$(
          printf '%s\n' "$versions_raw" | while IFS= read -r line; do
            [ -z "$line" ] && continue
            case "$line" in
              BEGIN|COMMIT|SET|"BEGIN READ ONLY") continue ;;
            esac
            if printf '%s' "$line" | grep -Eq '^[A-Za-z0-9._-]{1,200}$'; then
              printf '%s\n' "$line"
            else
              printf '[unrecognized version format]\n'
            fi
          done
        )"
      fi
    else
      versions_status="blocked_query_failed"
    fi
  fi
fi

case "$versions_status" in
  listed)
    if [ -n "$versions" ]; then
      versions_section="$(cat <<EOF
~~~text
$versions
~~~
EOF
)"
    else
      versions_section="No rows returned (the table is empty)."
    fi
    ;;
  not_found)
    versions_section="Not available: supabase_migrations.schema_migrations does not exist."
    ;;
  blocked_schema_privilege)
    versions_section="Not available: the role lacks USAGE on schema supabase_migrations."
    ;;
  blocked_table_privilege)
    versions_section="Not available: the role lacks SELECT on supabase_migrations.schema_migrations."
    ;;
  blocked_missing_version_column)
    versions_section="Not available: the table exists but has no version column."
    ;;
  *)
    versions_section="Not available: the version query failed; details were suppressed."
    ;;
esac

report="$(cat <<EOF
## Supabase Migration History Inspection

- Project reference verified: yes ($EXPECTED_PROJECT_REF)
- Read-only transaction: enforced (BEGIN READ ONLY)
- Default transaction read-only: enforced
- SQL executed: SELECT statements only
- Schema supabase_migrations exists: $schema_exists_human
- Table supabase_migrations.schema_migrations exists: $table_exists_human
- Schema USAGE privilege: $schema_usage_human
- Table SELECT privilege: $table_select_human
- version column present: $version_column_exists_human

### Recorded migration versions

$versions_section

No writes were performed. Secret and connection details were not printed.
EOF
)"

printf '%s\n' "$report"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf '%s\n' "$report" >> "$GITHUB_STEP_SUMMARY"
fi

case "$versions_status" in
  blocked_schema_privilege|blocked_table_privilege|blocked_missing_version_column|blocked_query_failed)
    exit 6
    ;;
esac

exit 0
