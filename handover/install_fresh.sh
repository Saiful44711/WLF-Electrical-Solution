#!/usr/bin/env bash
# WLF Electrical Solution - fresh database install (EMPTY Supabase project only).
# Usage:  ./handover/install_fresh.sh 'postgresql://postgres:<DB-PASSWORD>@<HOST>:5432/postgres'
# Needs psql (PostgreSQL client 15+). Stops at the first error and names the file.
# Never run this on the live project: it is for a new, empty database.
set -euo pipefail
DB_URL="${1:?Give the database connection string as the first argument}"
HERE="$(cd "$(dirname "$0")" && pwd)"
SQL_DIR="$HERE/../supabase"
if psql "$DB_URL" -X -tAc "select to_regclass('public.wlf_profiles') is not null" | grep -q t; then
  echo "STOP: WLF tables already exist in this database. This script is for an empty project only." >&2; exit 1
fi
n=0
while IFS= read -r f; do
  case "$f" in ''|\#*) continue;; esac
  n=$((n+1)); echo "[$n] $f"
  if ! psql "$DB_URL" -X -q -v ON_ERROR_STOP=1 -f "$SQL_DIR/$f" > "/tmp/wlf_install_$n.log" 2>&1; then
    echo "FAILED at $f - see /tmp/wlf_install_$n.log" >&2; tail -n 20 "/tmp/wlf_install_$n.log" >&2; exit 1
  fi
done < "$HERE/FRESH_INSTALL_ORDER.txt"
echo "Done: $n files. Next: create the first account in the app, then run supabase/02_FIRST_SUPER_ADMIN.sql with that email."
