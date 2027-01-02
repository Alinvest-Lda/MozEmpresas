#!/usr/bin/env bash
# Apply the reviewed release manifest with the official Supabase CLI.
#   release-migrations.sh plan  <database-url>   read-only: check and list what would run
#   release-migrations.sh apply <database-url>   apply exactly that list
# The CLI works in a temporary project holding the remote history plus the
# manifest, so no other repository file can be replayed and the ledger is
# written only by the CLI.
set -euo pipefail
export DO_NOT_TRACK=1 SUPABASE_TELEMETRY_DISABLED=1
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
mode="${1:?plan or apply}"; url="${2:?database url}"
[[ "$mode" == plan || "$mode" == apply ]] || { echo "Unknown mode: $mode" >&2; exit 2; }
python3 scripts/release/check-manifest.py

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/supabase/migrations"
printf 'project_id = "mozempresas-release"\n[db]\nmajor_version = %s\n[db.migrations]\nenabled = true\n[db.seed]\nenabled = false\n' "${SUPABASE_DB_MAJOR:-17}" > "$work/supabase/config.toml"

psql "$url" -v ON_ERROR_STOP=1 -At -F $'\t' -c "select version,coalesce(name,'') from supabase_migrations.schema_migrations order by version" > "$work/remote"
[[ -s "$work/remote" ]] || { echo "::error::The remote migration history is empty or unreadable." >&2; exit 1; }

# Entries nobody reviewed do not stop the release, but the audit must show them.
python3 - "$work/remote" <<'PY'
import csv, sys
known = {r["remote_name"] for r in csv.DictReader(open("docs/migration-history-reconciliation-20261224.csv", encoding="utf-8")) if r["remote_version"]}
known |= {line.split("\t")[0][15:-4] for line in open("scripts/release/manifest.tsv", encoding="utf-8") if not line.startswith("#")}
for line in open(sys.argv[1], encoding="utf-8"):
    version, name = line.rstrip("\n").split("\t")
    if name not in known:
        print(f"RECORDED OUTSIDE THE REPOSITORY: {version} {name}")
PY

# Placeholders are enough: the CLI compares versions and never re-runs these.
while IFS=$'\t' read -r version name; do
  printf -- '-- already in the remote history\n' > "$work/supabase/migrations/${version}_$(printf '%s' "${name:-applied}" | tr -c 'A-Za-z0-9_\n' '_').sql"
done < "$work/remote"

: > "$work/expected"
while IFS=$'\t' read -r file action _; do
  [[ "$action" == APPLY || "$action" == ONCE || "$action" == REPEAT ]] || continue
  version="${file:0:14}"; name="${file:15:-4}"
  if cut -f1 "$work/remote" | grep -qx "$version"; then
    [[ "$(awk -F'\t' -v v="$version" '$1==v{print $2}' "$work/remote")" == "$name" ]] || { echo "::error::Version $version is recorded remotely under another name." >&2; exit 1; }
    continue
  fi
  other="$(awk -F'\t' -v n="$name" '$2==n{print $1; exit}' "$work/remote")"
  if [[ -n "$other" && "$action" == ONCE ]]; then echo "ALREADY RECORDED: $name as $other"; continue; fi
  if [[ -n "$other" && "$action" == REPEAT ]]; then echo "RECORDED, RUNS AGAIN: $name as $other"; fi
  if [[ -n "$other" && "$action" == APPLY ]]; then
    echo "::error::$name is already recorded remotely under another version; review the manifest." >&2; exit 1
  fi
  cp "supabase/migrations/$file" "$work/supabase/migrations/$file"
  echo "$file" >> "$work/expected"
done < scripts/release/manifest.tsv

if [[ ! -s "$work/expected" ]]; then echo "PASS: the whole manifest is already applied."; exit 0; fi
supabase db push --workdir "$work" --db-url "$url" --include-all --dry-run > "$work/dry" 2>&1 || { cat "$work/dry" >&2; exit 1; }
grep -oE '[0-9]{14}_[A-Za-z0-9_]+\.sql' "$work/dry" | sort -u > "$work/planned"
if ! diff <(sort "$work/expected") "$work/planned"; then
  echo "::error::The CLI plan differs from the reviewed manifest." >&2; exit 1
fi
echo "PLAN: $(wc -l < "$work/expected") migrations"; cat "$work/expected"
[[ "$mode" == apply ]] || exit 0

psql "$url" -v ON_ERROR_STOP=1 -At -f scripts/release/privileges.sql > "$work/before"
supabase db push --workdir "$work" --db-url "$url" --include-all --yes > "$work/push" 2>&1 || {
  # Workflow logs are public: never print the row values PostgreSQL adds to errors.
  grep -vE 'DETAIL|Failing row|Key \(|"migrations":' "$work/push" >&2 || true
  echo "::error::Stopped. Earlier migrations of the list stay recorded; correct the cause and run again to continue." >&2; exit 1; }
missing="$(comm -23 <(cut -c1-14 "$work/expected" | sort) <(psql "$url" -v ON_ERROR_STOP=1 -Atc "select version from supabase_migrations.schema_migrations" | sort))"
[[ -z "$missing" ]] || { echo "::error::Not recorded after apply: $missing" >&2; exit 1; }
echo "PASS: $(wc -l < "$work/expected") migrations applied and recorded."
psql "$url" -v ON_ERROR_STOP=1 -At -f scripts/release/privileges.sql > "$work/after"
python3 scripts/release/check-privileges.py "$work/before" "$work/after"
psql "$url" -q -v ON_ERROR_STOP=1 -f scripts/release/verify-release.sql
python3 scripts/release/app-database-contract.py | psql "$url" -q -v ON_ERROR_STOP=1
