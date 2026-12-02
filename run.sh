#!/usr/bin/env bash
# Rebuilds the olist schema from data/ and writes the check and analysis output to results/.
# Connects with psql's default user. For Docker:
#   PGPASSWORD=postgres PSQL="psql -h localhost -U postgres" ./run.sh
set -euo pipefail
cd "$(dirname "$0")"

PSQL="${PSQL:-psql}"
DB="${DB:-olist_sales}"
mkdir -p results

if ! "$PSQL" -d postgres -v ON_ERROR_STOP=1 -c "SELECT 1" >/dev/null; then
  echo "psql could not connect. Start PostgreSQL, or set PSQL to the client you want." >&2
  exit 1
fi

"$PSQL" -d postgres -v ON_ERROR_STOP=1 <<'SQL'
SELECT format('CREATE DATABASE %I ENCODING %L', 'olist_sales', 'UTF8')
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'olist_sales')
\gexec
SQL

run_sql() {
  local file="$1"
  local out="${2:-}"
  echo "== $file"
  if [[ -n "$out" ]]; then
    "$PSQL" -d "$DB" -v ON_ERROR_STOP=1 -f "$file" | tee "$out"
  else
    "$PSQL" -d "$DB" -v ON_ERROR_STOP=1 -f "$file"
  fi
}

run_sql 01_schema.sql
run_sql 02_load.sql results/load_counts.txt
run_sql 02_indexes.sql
run_sql 03_data_quality.sql results/data_quality.txt
run_sql 04_views.sql
run_sql 05_analysis.sql results/analysis.txt
