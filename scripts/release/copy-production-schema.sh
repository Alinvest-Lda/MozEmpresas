#!/usr/bin/env bash
# Copy the production schema and migration versions, never its rows, into an
# empty disposable database (PG* variables). Output stays on the runner.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
source_url="${1:?source database url}"; : "${PGHOST:?}" "${PGDATABASE:?}"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
[[ "$(psql -Atc "select count(*) from pg_class where relnamespace='public'::regnamespace")" == 0 ]] || {
  echo "Refusing to run: the target database is not empty." >&2; exit 1; }
psql -q -v ON_ERROR_STOP=1 -f scripts/release/rehearsal/platform-roles.sql
psql -q -v ON_ERROR_STOP=1 -f scripts/release/rehearsal/platform-auth-storage.sql
psql -q -v ON_ERROR_STOP=1 -f scripts/release/rehearsal/platform-stub.sql >/dev/null
psql "$source_url" -v ON_ERROR_STOP=1 -Atc "select format('do \$r\$ begin if not exists(select 1 from pg_roles where rolname=%L) then create role %I nologin; end if; end \$r\$;',rolname,rolname) from pg_roles where rolname !~ '^pg_'" > "$work/roles.sql"
psql -q -v ON_ERROR_STOP=1 -f "$work/roles.sql"
psql -q -v ON_ERROR_STOP=1 -c "drop schema auth cascade" -c "drop schema storage cascade" -c "drop schema if exists private cascade" -c "alter database \"$PGDATABASE\" set search_path=public,extensions"
# Extensions live where production has them: their functions count as public objects.
# The ones this server lacks (scheduler, vault, ...) keep the stand-ins.
psql -q -v ON_ERROR_STOP=1 -c "drop extension if exists pgcrypto,pg_trgm,\"uuid-ossp\",unaccent,citext cascade"
psql "$source_url" -v ON_ERROR_STOP=1 -At -F $'\t' -c "select e.extname,n.nspname from pg_extension e join pg_namespace n on n.oid=e.extnamespace where n.nspname !~ '^pg_' order by 1" > "$work/extensions"
psql -v ON_ERROR_STOP=1 -Atc "select name from pg_available_extensions" > "$work/available"
while IFS=$'\t' read -r extension schema; do
  grep -qxF "$extension" "$work/available" || continue
  psql -q -v ON_ERROR_STOP=1 -v e="$extension" -v s="$schema" >/dev/null <<'SQL'
create schema if not exists :"s";
create extension if not exists :"e" with schema :"s";
SQL
done < "$work/extensions"
# pg_dump writes grants relative to PostgreSQL's own defaults, so the stand-in ones must go first.
psql -q -v ON_ERROR_STOP=1 -c "alter default privileges in schema public revoke all on tables from anon,authenticated,service_role" -c "alter default privileges in schema public revoke all on functions from anon,authenticated,service_role" -c "alter default privileges in schema public revoke all on sequences from anon,authenticated,service_role"
pg_dump "$source_url" --schema-only --no-owner --no-publications --no-subscriptions \
  --schema=public --schema=private --schema=auth --schema=storage > "$work/schema.sql"
# The target already has an empty public schema, and extensions are stand-ins.
sed -i -E '/^CREATE SCHEMA public;$/d' "$work/schema.sql"
psql -q -v ON_ERROR_STOP=1 -f "$work/schema.sql" >/dev/null
psql -q -v ON_ERROR_STOP=1 -c "create schema if not exists supabase_migrations" -c "create table supabase_migrations.schema_migrations(version text primary key,statements text[],name text)"
psql "$source_url" -v ON_ERROR_STOP=1 -c "\copy (select version,name from supabase_migrations.schema_migrations) to '$work/ledger'"
psql -q -v ON_ERROR_STOP=1 -c "\copy supabase_migrations.schema_migrations(version,name) from '$work/ledger'"
psql "$source_url" -v ON_ERROR_STOP=1 -At -f scripts/release/privileges.sql > "$work/source"
psql -v ON_ERROR_STOP=1 -At -f scripts/release/privileges.sql > "$work/copy"
cmp -s "$work/source" "$work/copy" || { echo "::error::The copy does not carry the same privileges as production." >&2; diff "$work/source" "$work/copy" | grep -c "^[<>]" >&2 || true; diff "$work/source" "$work/copy" | head -40 >&2 || true; exit 1; }
echo "PASS: production schema copied without rows ($(wc -l < "$work/ledger") recorded migrations)."
