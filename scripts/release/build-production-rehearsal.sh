#!/usr/bin/env bash
# Rebuild the production schema recorded on 2026-12-24 in an empty, disposable
# database: the live schema captured on 2026-10-25 plus every later migration in
# the production ledger, in the order production applied them. Uses PG* variables.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
: "${PGHOST:?}" "${PGDATABASE:?}"
fixtures=scripts/release/rehearsal
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
[[ "$(psql -Atc "select count(*) from pg_class where relnamespace='public'::regnamespace")" == 0 ]] || {
  echo "Refusing to run: the target database is not empty." >&2; exit 1; }

# The browser tests provide the real Auth and Storage schemas beforehand.
psql -q -v ON_ERROR_STOP=1 -f "$fixtures/platform-roles.sql"
[[ -n "${PLATFORM_SCHEMAS_READY:-}" ]] || psql -q -v ON_ERROR_STOP=1 -f "$fixtures/platform-auth-storage.sql"
psql -q -v ON_ERROR_STOP=1 -f "$fixtures/platform-stub.sql" >/dev/null
psql -q -v ON_ERROR_STOP=1 -c "create schema if not exists private" -c "alter database \"$PGDATABASE\" set search_path=public,extensions"

# The October snapshot is a catalogue reconstruction, so it needs several passes.
sed -E 's/NO FORCE FORCE/FORCE/; s/ FORCE FORCE / FORCE /' database/baseline/20261025_live_public_schema.sql > "$work/all.sql"
grep -vE '^ALTER TABLE .* ADD CONSTRAINT' "$work/all.sql" > "$work/1.sql"
grep -E '^ALTER TABLE .* ADD CONSTRAINT' "$work/all.sql" | grep -E 'UNIQUE|PRIMARY KEY' > "$work/2.sql"
grep -E '^ALTER TABLE .* ADD CONSTRAINT' "$work/all.sql" | grep -vE 'UNIQUE|PRIMARY KEY' > "$work/3.sql"
psql -q -v ON_ERROR_STOP=1 -c "set check_function_bodies=off" -f "$fixtures/missing-sources/00000000000001_private_user_managed_business_ids.sql"
for part in 1 2 3 1; do psql -q -f "$work/$part.sql" >/dev/null 2>"$work/snapshot.err" || true; done
# Everything exists by the last pass; any other error is an object silently lost.
if grep ERROR "$work/snapshot.err" | grep -v 'already exists'; then echo "The snapshot was not fully rebuilt." >&2; exit 1; fi
psql -q -v ON_ERROR_STOP=1 -f "$fixtures/missing-sources/00000000000000_private_partner_access_grants.sql"
psql -q -v ON_ERROR_STOP=1 <<'SQL'
create schema if not exists supabase_migrations;
create table supabase_migrations.schema_migrations(version text primary key,statements text[],name text);
SQL

python3 - "$work/ledger" <<'PY'
import csv, json, sys
known = {str(m["version"]) for m in json.load(open("database/baseline/20261025_live_schema_inventory.json"))["migrations"]}
ledger = {}
for r in csv.DictReader(open("docs/migration-history-reconciliation-20261224.csv", encoding="utf-8")):
    version = r["remote_version"]
    # One ledger row can match two local copies of the same file; keep the exact one.
    if version and (version not in ledger or r["classification"] == "EXACT_VERSION_AND_NAME"):
        ledger[version] = (r["remote_name"], r["local_file"])
with open(sys.argv[1], "w", encoding="utf-8") as out:
    for version, (name, file) in sorted(ledger.items()):
        out.write(f"{version}\t{name}\t{'-' if version in known else file or '?'}\n")
PY

applied=0
while IFS=$'\t' read -r version name file; do
  path=""
  case "$file" in
    -) ;;
    '?') [[ -f "$fixtures/missing-sources/$version.sql" ]] && path="$fixtures/missing-sources/$version.sql" ;;
    *) path="supabase/migrations/$file" ;;
  esac
  if [[ -n "$path" ]]; then
    # Extensions are stubbed; MAINTAIN only exists from PostgreSQL 17.
    if ! sed -E '/^ *create extension.*(pg_cron|pg_net|vault)/Id; s/, *maintain//Ig' "$path" \
        | psql -q -1 -v ON_ERROR_STOP=1 >/dev/null 2>"$work/err"; then
      echo "Rehearsal build failed at $version ($file)" >&2; grep -m3 ERROR "$work/err" >&2; exit 1
    fi
    applied=$((applied+1))
  fi
  printf "insert into supabase_migrations.schema_migrations(version,name,statements) values('%s','%s','{}');\n" "$version" "$name" >> "$work/ledger.sql"
done < "$work/ledger"
psql -q -v ON_ERROR_STOP=1 -1 -f "$work/ledger.sql"

# Production records this RBAC foundation under an alternate migration version.
# The 2026-10-25 schema snapshot predates it, so the reconstructed schema must
# restore the canonical migration before later migrations depend on its table.
if [[ "$(psql -Atc "select to_regclass('public.platform_role_permissions') is null")" == "t" ]]; then
  psql -q -v ON_ERROR_STOP=1 -f supabase/migrations/20261224040000_platform_admin_rbac_roles_and_permissions.sql
fi

echo "PASS: rebuilt production of 2026-12-24 ($applied migrations replayed, $(wc -l < "$work/ledger") ledger rows)."
