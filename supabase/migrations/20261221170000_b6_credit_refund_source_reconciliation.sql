-- Reconcile credit refunds with their original consumption ledger entry.
-- Scope is limited to the three refund source types currently implemented.
create or replace function public.guard_credit_refund_source()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_source_reference_type text;
  v_source public.credit_transactions%rowtype;
begin
  if new.type <> 'REFUND' then
    return new;
  end if;

  v_source_reference_type := case new.reference_type
    when 'PARTNER_AD_CAMPAIGN' then 'PARTNER_AD_CAMPAIGN'
    when 'PLATFORM_SERVICE_ORDER' then 'PLATFORM_SERVICE_ORDER'
    when 'BUSINESS_PROMOTION_CANCEL' then 'BUSINESS_PROMOTION'
    else null
  end;

  if v_source_reference_type is null or new.reference_id is null then
    raise exception 'CREDIT_REFUND_SOURCE_NOT_SUPPORTED';
  end if;

  select * into v_source
  from public.credit_transactions
  where reference_type = v_source_reference_type
    and reference_id = new.reference_id
    and type = 'CONSUMPTION'
  for key share;

  if not found
     or v_source.wallet_id is distinct from new.wallet_id
     or v_source.credits >= 0
     or -v_source.credits <> new.credits then
    raise exception 'CREDIT_REFUND_SOURCE_NOT_FOUND_OR_MISMATCH';
  end if;

  return new;
end;
$function$;

revoke all on function public.guard_credit_refund_source() from public, anon, authenticated;

drop trigger if exists credit_transactions_refund_source_guard on public.credit_transactions;
create trigger credit_transactions_refund_source_guard
before insert on public.credit_transactions
for each row
when (new.type = 'REFUND')
execute function public.guard_credit_refund_source();

-- Enforce one refund ledger movement per source operation.
do $migration$
begin
  if exists (
    select 1 from public.credit_transactions
    where type='REFUND'
      and reference_type in ('PLATFORM_SERVICE_ORDER','BUSINESS_PROMOTION_CANCEL')
      and reference_id is not null
    group by reference_type,reference_id
    having count(*)>1
  ) then
    raise exception 'B6.8_DUPLICATE_CREDIT_REFUND_LEDGER_ROWS';
  end if;
end
$migration$;

create unique index if not exists credit_transactions_platform_service_refund_once_uidx
  on public.credit_transactions(reference_type,reference_id)
  where type='REFUND'
    and reference_type='PLATFORM_SERVICE_ORDER'
    and reference_id is not null;

create unique index if not exists credit_transactions_business_promotion_refund_once_uidx
  on public.credit_transactions(reference_type,reference_id)
  where type='REFUND'
    and reference_type='BUSINESS_PROMOTION_CANCEL'
    and reference_id is not null;
