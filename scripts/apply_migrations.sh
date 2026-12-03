#!/usr/bin/env bash
set -euo pipefail

# Apply SQL migrations in supabase/migrations in sorted order using psql
# Requires: SUPABASE_DB_URL environment variable (parsed locally; never passed to psql as an argument).

EXPECTED_PROJECT_REF='afzawruwlvwuqbzohqrj'

die() {
  printf '%s\n' "$1" >&2
  exit 2
}

url_decode() {
  local encoded="$1" out='' i=0 ch hex
  while (( i < ${#encoded} )); do
    ch=${encoded:i:1}
    if [[ "$ch" == '%' ]]; then
      hex=${encoded:i+1:2}
      [[ "$hex" =~ ^[0-9A-Fa-f]{2}$ ]] || return 1
      [[ "${hex^^}" != '00' ]] || return 1
      printf -v ch '%b' "\\x$hex"
      [[ "$ch" =~ [[:cntrl:]] ]] && return 1
      out+="$ch"
      i=$(( i + 3 ))
    else
      out+="$ch"
      i=$(( i + 1 ))
    fi
  done
  printf '%s' "$out"
}

parse_supabase_db_url() {
  local raw_url="${SUPABASE_DB_URL:-}"
  [[ -n "$raw_url" ]] || die 'SUPABASE_DB_URL not set. Aborting.'
  [[ "$raw_url" != *[[:space:]]* && "$raw_url" != *[[:cntrl:]]* ]] || die 'Malformed SUPABASE_DB_URL. Aborting.'

  local url_re='^([a-zA-Z][a-zA-Z0-9+.-]*)://([^/?#]*)@([^/?#]*)(/[^?#]*)?(\?[^#]*)?$'
  [[ "$raw_url" =~ $url_re ]] || die 'Malformed SUPABASE_DB_URL. Aborting.'

  local scheme="${BASH_REMATCH[1],,}"
  local userinfo="${BASH_REMATCH[2]}"
  local hostport="${BASH_REMATCH[3]}"
  local path="${BASH_REMATCH[4]:-}"
  local query="${BASH_REMATCH[5]:-}"

  [[ "$scheme" == postgres || "$scheme" == postgresql ]] || die 'Unsupported database URL scheme. Aborting.'
  [[ -n "$userinfo" && "$userinfo" == *:* ]] || die 'Missing database credentials. Aborting.'

  local user_enc="${userinfo%%:*}"
  local password_enc="${userinfo#*:}"
  [[ -n "$user_enc" && -n "$password_enc" ]] || die 'Missing database credentials. Aborting.'
  [[ "$password_enc" != *:* ]] || die 'Ambiguous database credentials. Aborting.'

  local user password
  user=$(url_decode "$user_enc") || die 'Malformed database credentials. Aborting.'
  password=$(url_decode "$password_enc") || die 'Malformed database credentials. Aborting.'
  [[ -n "$user" && -n "$password" ]] || die 'Missing database credentials. Aborting.'
  [[ "$user" != *[[:cntrl:]]* && "$password" != *[[:cntrl:]]* ]] || die 'Malformed database credentials. Aborting.'

  [[ -n "$hostport" && "$hostport" == *:* && "$hostport" != *'['* && "$hostport" != *']'* ]] || die 'Malformed database host or port. Aborting.'
  local host="${hostport%:*}"
  local port="${hostport##*:}"
  [[ -n "$host" && "$host" != *:* ]] || die 'Malformed database host. Aborting.'
  [[ "$port" =~ ^[0-9]+$ ]] || die 'Malformed database port. Aborting.'
  case "$port" in
    5432|6543) ;;
    *) die 'Database port is not allowed. Aborting.' ;;
  esac

  [[ "$path" == /postgres ]] || die 'Database name is missing or unexpected. Aborting.'

  local sslmode='' sslmode_seen=0
  if [[ -n "$query" ]]; then
    local pairs=() pair key value key_lc
    IFS='&' read -r -a pairs <<< "${query#?}"
    for pair in "${pairs[@]}"; do
      [[ -n "$pair" && "$pair" == *=* ]] || die 'Malformed database URL options. Aborting.'
      key="${pair%%=*}"
      value="${pair#*=}"
      key_lc="${key,,}"
      case "$key_lc" in
        sslmode)
          sslmode_seen=$(( sslmode_seen + 1 ))
          (( sslmode_seen == 1 )) || die 'Ambiguous SSL mode. Aborting.'
          sslmode=$(url_decode "$value") || die 'Malformed SSL mode. Aborting.'
          ;;
        host|port|dbname|user|password)
          die 'Ambiguous database URL options. Aborting.'
          ;;
      esac
    done
  fi

  [[ -n "$sslmode" ]] || die 'SSL mode is required. Aborting.'
  case "${sslmode,,}" in
    require|verify-ca|verify-full) ;;
    *) die 'SSL mode is weaker than require. Aborting.' ;;
  esac

  local host_lc="${host,,}"
  if [[ "$host_lc" == "db.${EXPECTED_PROJECT_REF}.supabase.co" ]]; then
    [[ "$user" == postgres ]] || die 'Database credentials do not match the expected project. Aborting.'
  elif [[ "$host_lc" =~ ^[a-z0-9-]+\.pooler\.supabase\.com$ ]]; then
    [[ "$user" == "postgres.${EXPECTED_PROJECT_REF}" ]] || die 'Database credentials do not match the expected project. Aborting.'
  else
    die 'Database host does not match the expected project. Aborting.'
  fi

  PGHOST="$host"
  PGPORT="$port"
  PGDATABASE='postgres'
  PGUSER="$user"
  PGPASSWORD="$password"
  PGSSLMODE="${sslmode,,}"

  export PGHOST PGPORT PGDATABASE PGUSER PGSSLMODE
}

parse_supabase_db_url
unset SUPABASE_DB_URL

MIGRATIONS_DIR="$(pwd)/supabase/migrations"
if [ ! -d "$MIGRATIONS_DIR" ]; then
  echo "Migrations dir not found: $MIGRATIONS_DIR"
  exit 1
fi

shopt -s nullglob
migration_files=("$MIGRATIONS_DIR"/*.sql)
shopt -u nullglob

if [ ${#migration_files[@]} -eq 0 ]; then
  echo "No SQL migration files found in $MIGRATIONS_DIR. Aborting."
  exit 1
fi

mapfile -d '' migration_files < <(printf '%s\0' "${migration_files[@]}" | sort -z)

for f in "${migration_files[@]}"; do
  echo "Applying migration: $f"
  PGPASSWORD="$PGPASSWORD" psql -X -w -v ON_ERROR_STOP=1 -f "$f"
done

echo "All migrations applied."
