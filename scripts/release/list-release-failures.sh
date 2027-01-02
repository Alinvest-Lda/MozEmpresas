#!/usr/bin/env bash
# After a failed rehearsal, try every planned migration on its own on another copy,
# so that one audit shows all the problems. Uses PG* variables; local databases only.
#   list-release-failures.sh <untouched copy of the database>
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
export PGDATABASE="${1:?database}"
[[ "${PGHOST:?}" == localhost || "$PGHOST" == 127.0.0.1 ]] || { echo "Refusing to run outside a local database." >&2; exit 1; }
psql -v ON_ERROR_STOP=1 -At -F $'\t' -c "select version,name from supabase_migrations.schema_migrations" > "/tmp/recorded.$$"; trap 'rm -f "/tmp/recorded.$$"' EXIT
failures=0
while IFS=$'\t' read -r file action _; do
  [[ "$action" == APPLY || "$action" == ONCE || "$action" == REPEAT ]] || continue
  [[ "$action" == ONCE ]] && cut -f2 "/tmp/recorded.$$" | grep -qxF "${file:15:-4}" && continue
  if ! error="$(psql -q -1 -v ON_ERROR_STOP=1 -f "supabase/migrations/$file" 2>&1 >/dev/null)"; then
    failures=$((failures+1)); echo "FAILS: $file: $(grep -m1 -oE 'ERROR:.*' <<< "$error" | cut -c1-300)"
  fi
done < scripts/release/manifest.tsv
echo "$failures planned migrations fail (later ones may fail because of earlier ones)."
