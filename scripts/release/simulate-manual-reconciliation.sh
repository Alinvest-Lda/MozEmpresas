#!/usr/bin/env bash
# Put a rebuilt production database in the other state it may be in: the ONCE and
# REPEAT rows of the manifest already applied by hand, recorded under other versions.
# For disposable databases only. Uses PG* variables.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
[[ "${PGHOST:?}" == localhost || "$PGHOST" == 127.0.0.1 ]] || { echo "Refusing to run outside a local database." >&2; exit 1; }
count=0
while IFS=$'\t' read -r file action _; do
  [[ "$action" == ONCE || "$action" == REPEAT ]] || continue
  count=$((count+1))
  psql -q -v ON_ERROR_STOP=1 -f "supabase/migrations/$file" >/dev/null
  psql -q -v ON_ERROR_STOP=1 -c "insert into supabase_migrations.schema_migrations(version,name,statements) values('202612319$(printf '%05d' "$count")','${file:15:-4}','{}')"
done < scripts/release/manifest.tsv
echo "PASS: $count migrations applied by hand under other versions."
