#!/usr/bin/env bash
# Rehearse the production audit itself: copy a database laid out like the hosted
# one (platform extensions, part of the release already applied) and release on the copy.
#   rehearse-hosted-copy.sh <source container> <source port> <target port>
# PGDATABASE is a rebuilt production database in the source container. Local only.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
container="${1:?source container}"; source_port="${2:?source port}"; target_port="${3:?target port}"
export PGHOST=127.0.0.1 PGUSER=postgres PGPASSWORD=rehearsal
source_url="postgresql://postgres:rehearsal@127.0.0.1:$source_port/${PGDATABASE:?}?sslmode=disable"
target_url="postgresql://postgres:rehearsal@127.0.0.1:$target_port/rehearsal?sslmode=disable"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT

# Extensions the disposable server lacks, in the schemas the platform uses.
for item in pg_cron:pg_catalog supabase_vault:vault pg_graphql:graphql pg_net:extensions; do
  name="${item%:*}"
  printf "comment = 'stand-in'\ndefault_version = '1.0'\nrelocatable = false\nschema = %s\n" "${item#*:}" > "$work/$name.control"
  echo 'select 1;' > "$work/$name--1.0.sql"
  for file in "$work/$name.control" "$work/$name--1.0.sql"; do
    docker exec -i "$container" sh -c "cat > /usr/share/postgresql/17/extension/$(basename "$file")" < "$file"
  done
done
export PGPORT="$source_port"
bash scripts/release/simulate-manual-reconciliation.sh
psql -q -v ON_ERROR_STOP=1 -c "create schema if not exists graphql" -c "create extension pg_cron" -c "create extension supabase_vault" \
  -c "create extension pg_graphql" -c "create extension pg_net" -c "create extension pg_stat_statements with schema extensions" \
  -c "alter extension citext set schema extensions"

# Functions edited by hand: same behaviour, other text. Later migrations edit them by exact fragments.
psql -q -v ON_ERROR_STOP=1 <<'SQL'
do $drift$
declare v record;
begin
  for v in select oid from pg_proc where pronamespace in ('public'::regnamespace,'private'::regnamespace) and proname in (
    'admin_cancel_partner_ad_campaign','admin_get_mpesa_gateway_config','admin_save_mpesa_gateway_config_internal','request_promotion_with_mpesa',
    'admin_create_partner_ad_campaign_bank_transfer','admin_issue_partner_invoice','admin_update_partner_contract_renewal_f363') loop
    execute replace(pg_get_functiondef(v.oid),';',' ;');
  end loop;
end $drift$;
SQL

# Objects that exist only in the hosted database.
psql -q -v ON_ERROR_STOP=1 <<'SQL'
revoke select on public.contact_messages from authenticated;
alter table public.partner_operational_audit add constraint partner_operational_audit_action_check check(action in ('CREATED','UPDATED','STATUS_CHANGED'));
create function public.capture_partner_operational_audit() returns trigger language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
begin
  insert into public.partner_operational_audit(account_id,entity_type,entity_id,action,actor_user_id,before_state,after_state,reason)
  values(new.account_id,tg_argv[0],new.id,'UPDATED',auth.uid(),to_jsonb(old),to_jsonb(new),current_setting('app.partner_change_reason',true));
  return new;
end $$;
revoke all on function public.capture_partner_operational_audit() from public,anon,authenticated;
create trigger partner_contracts_operational_audit after update on public.partner_contracts for each row execute function public.capture_partner_operational_audit('PARTNER_CONTRACT');
SQL

# The client must not be older than the server.
mkdir "$work/bin"; printf '#!/bin/sh\nexec docker exec -i %s pg_dump "$@"\n' "$container" > "$work/bin/pg_dump"; chmod +x "$work/bin/pg_dump"
export PGPORT="$target_port" PGDATABASE=rehearsal
PATH="$work/bin:$PATH" bash scripts/release/copy-production-schema.sh "$source_url"
psql -q -d postgres -c 'create database untouched template rehearsal' -c 'alter database untouched set search_path=public,extensions'
bash scripts/release/report-drift.sh untouched expected | tee "$work/drift"
grep -q '^DRIFT spacing only: function admin_cancel_partner_ad_campaign' "$work/drift"
[[ "$(grep -c '^DRIFT' "$work/drift")" == 10 ]] || { echo "Unexpected differences." >&2; exit 1; }
bash scripts/release/list-release-failures.sh untouched | tee "$work/failures"
grep -q '^0 planned' "$work/failures"
bash scripts/release/release-migrations.sh apply "$target_url"
bash scripts/release/check-released-copy.sh "$target_url"
echo "PASS: the audit works on a database laid out like the hosted one."
