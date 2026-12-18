#!/usr/bin/env bash
set -euo pipefail

: "${DATABASE_URL:?DATABASE_URL is required}"

campaign_id="30000000-0000-4000-8000-000000000004"
super_admin_id="20000000-0000-4000-8000-000000000001"
account_id="10000000-0000-4000-8000-000000000001"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

psql "$DATABASE_URL" -v ON_ERROR_STOP=1 <<'SQL'
insert into public.partner_ad_campaigns(id,title,account_id,price_mzn,status)
values ('30000000-0000-4000-8000-000000000004','Concurrent issuance campaign',
        '10000000-0000-4000-8000-000000000001',1400,'REQUESTED');

create or replace function public.ci_delay_campaign_status_update()
returns trigger language plpgsql as $$
begin
  perform pg_sleep(2);
  return new;
end;
$$;
drop trigger if exists ci_delay_campaign_status_update on public.partner_ad_campaigns;
create trigger ci_delay_campaign_status_update
before update of status on public.partner_ad_campaigns
for each row execute function public.ci_delay_campaign_status_update();
SQL

issue_sql="select set_config('request.jwt.claim.sub','${super_admin_id}',false); select public.admin_issue_partner_ad_payment('${campaign_id}'::uuid,'BANK_TRANSFER',1400);"
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc "$issue_sql" >"$tmp_dir/first.log" 2>&1 &
first_pid=$!
sleep 0.2
set +e
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc "$issue_sql" >"$tmp_dir/second.log" 2>&1 &
second_pid=$!
wait "$first_pid"
first_status=$?
wait "$second_pid"
second_status=$?
set -e

if [ "$first_status" -ne 0 ]; then
  cat "$tmp_dir/first.log"
  echo "First concurrent issuance unexpectedly failed" >&2
  exit 1
fi
if [ "$second_status" -eq 0 ] || ! grep -q "CAMPAIGN_PAYMENT_ALREADY_ISSUED" "$tmp_dir/second.log"; then
  cat "$tmp_dir/second.log"
  echo "Concurrent duplicate issuance was not rejected by the campaign lock" >&2
  exit 1
fi

psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v campaign_id="$campaign_id" <<'SQL'
do $verify$
declare
  v_campaign uuid := :'campaign_id';
begin
  if (select count(*) from public.financial_payments where campaign_id=v_campaign) <> 1 then
    raise exception 'Concurrent issuance created more than one financial payment';
  end if;
  if (select count(*) from public.partner_ad_payment_orders where campaign_id=v_campaign) <> 1 then
    raise exception 'Concurrent issuance created more than one payment order';
  end if;
  if (select status from public.partner_ad_payment_orders where campaign_id=v_campaign) <> 'PENDING' then
    raise exception 'Concurrent issuance left the payment order in an unexpected state';
  end if;
end
$verify$;
drop trigger if exists ci_delay_campaign_status_update on public.partner_ad_campaigns;
drop function if exists public.ci_delay_campaign_status_update();
SQL

echo "Concurrent campaign payment issuance serialized: one pending order and one payment."
