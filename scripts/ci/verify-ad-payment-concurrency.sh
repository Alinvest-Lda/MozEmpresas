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

payment_count="$(psql "$DATABASE_URL" -Atqc "select count(*) from public.financial_payments where campaign_id='${campaign_id}'")"
order_count="$(psql "$DATABASE_URL" -Atqc "select count(*) from public.partner_ad_payment_orders where campaign_id='${campaign_id}'")"
order_status="$(psql "$DATABASE_URL" -Atqc "select status from public.partner_ad_payment_orders where campaign_id='${campaign_id}'")"

if [ "$payment_count" != "1" ] || [ "$order_count" != "1" ] || [ "$order_status" != "PENDING" ]; then
  echo "Unexpected concurrent issuance result: payments=$payment_count orders=$order_count status=$order_status" >&2
  exit 1
fi

campaign_status="$(psql "$DATABASE_URL" -Atqc "select status from public.partner_ad_campaigns where id='${campaign_id}'")"
if [ "$campaign_status" = "ACTIVE" ]; then
  echo "Campaign became active before payment settlement" >&2
  exit 1
fi

payment_id="$(psql "$DATABASE_URL" -Atqc "select financial_payment_id from public.partner_ad_payment_orders where campaign_id='${campaign_id}'")"

psql "$DATABASE_URL" -v ON_ERROR_STOP=1 <<'SQL'
create or replace function public.ci_delay_financial_payment_settlement()
returns trigger language plpgsql as $function$
begin
  if old.status='PENDING' and new.status='CONFIRMED' then
    perform pg_sleep(2);
  end if;
  return new;
end;
$function$;
drop trigger if exists ci_delay_financial_payment_settlement on public.financial_payments;
create trigger ci_delay_financial_payment_settlement
before update of status on public.financial_payments
for each row execute function public.ci_delay_financial_payment_settlement();
SQL

confirm_sql="select set_config('request.jwt.claim.sub','${super_admin_id}',false); select public.admin_confirm_partner_bank_transfer('${payment_id}','CI concurrent settlement');"
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc "$confirm_sql" >"$tmp_dir/confirm-first.log" 2>&1 &
confirm_first_pid=$!
sleep 0.2
set +e
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc "$confirm_sql" >"$tmp_dir/confirm-second.log" 2>&1 &
confirm_second_pid=$!
wait "$confirm_first_pid"
confirm_first_status=$?
wait "$confirm_second_pid"
confirm_second_status=$?
set -e

if [ "$confirm_first_status" -ne 0 ]; then
  cat "$tmp_dir/confirm-first.log"
  echo "First concurrent settlement unexpectedly failed" >&2
  exit 1
fi
if [ "$confirm_second_status" -eq 0 ] || ! grep -q "PAYMENT_NOT_PENDING" "$tmp_dir/confirm-second.log"; then
  cat "$tmp_dir/confirm-second.log"
  echo "Concurrent duplicate settlement was not rejected" >&2
  exit 1
fi

payment_status="$(psql "$DATABASE_URL" -Atqc "select status from public.financial_payments where id='${payment_id}'")"
order_status="$(psql "$DATABASE_URL" -Atqc "select status from public.partner_ad_payment_orders where campaign_id='${campaign_id}'")"
campaign_status="$(psql "$DATABASE_URL" -Atqc "select status from public.partner_ad_campaigns where id='${campaign_id}'")"
notification_count="$(psql "$DATABASE_URL" -Atqc "select count(*) from public.notifications where resource_id='${campaign_id}' and title='Transferência bancária confirmada'")"

if [ "$payment_status" != "CONFIRMED" ] || [ "$order_status" != "PAID" ] || [ "$campaign_status" != "APPROVED" ] || [ "$notification_count" != "1" ]; then
  echo "Unexpected concurrent settlement result: payment=$payment_status order=$order_status campaign=$campaign_status notifications=$notification_count" >&2
  exit 1
fi

psql "$DATABASE_URL" -v ON_ERROR_STOP=1 <<'SQL'
drop trigger if exists ci_delay_campaign_status_update on public.partner_ad_campaigns;
drop function if exists public.ci_delay_campaign_status_update();
drop trigger if exists ci_delay_financial_payment_settlement on public.financial_payments;
drop function if exists public.ci_delay_financial_payment_settlement();
SQL

echo "Concurrent issuance and settlement serialized: one payment, one paid order and one notification."
