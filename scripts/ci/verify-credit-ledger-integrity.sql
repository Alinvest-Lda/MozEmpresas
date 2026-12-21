-- Apply the B6.7-B6.10 migrations in order before running this verifier.
do $verify$
declare v_wallet_id uuid; v_business uuid:='10000000-0000-4000-8000-000000000001';
begin
  if not exists(select 1 from pg_indexes where indexname='credit_transactions_partner_campaign_refund_once_uidx')
     or not exists(select 1 from pg_indexes where indexname='credit_transactions_platform_service_refund_once_uidx')
     or not exists(select 1 from pg_indexes where indexname='credit_transactions_business_promotion_refund_once_uidx') then
    raise exception 'B6.7/B6.8 refund idempotency indexes missing';
  end if;
  if not exists(select 1 from pg_trigger where tgrelid='public.credit_transactions'::regclass
    and tgname='credit_transactions_refund_source_guard' and not tgisinternal)
    or not exists(select 1 from pg_trigger where tgrelid='public.credit_transactions'::regclass
    and tgname='credit_transactions_immutable' and not tgisinternal) then
    raise exception 'B6.8/B6.9 ledger triggers missing';
  end if;
  if has_table_privilege('service_role','public.business_credit_wallets','INSERT')
     or has_table_privilege('service_role','public.business_credit_wallets','UPDATE')
     or has_table_privilege('service_role','public.business_credit_wallets','DELETE')
     or has_table_privilege('service_role','public.business_credit_wallets','TRUNCATE') then
    raise exception 'B6.10 direct wallet write privileges remain';
  end if;
  if has_table_privilege('service_role','public.credit_transactions','UPDATE')
     or has_table_privilege('service_role','public.credit_transactions','DELETE')
     or has_table_privilege('service_role','public.credit_transactions','TRUNCATE') then
    raise exception 'B6.9 direct ledger mutation privileges remain';
  end if;
  if not has_table_privilege('service_role','public.credit_transactions','INSERT') then
    raise exception 'B6.9 unexpectedly revoked ledger INSERT';
  end if;
end
$verify$;

-- The service role cannot mutate the wallet table directly.
set role service_role;
do $wallet_denials$
begin
  begin
    insert into public.business_credit_wallets(business_id,balance_credits)
    values('20000000-0000-4000-8000-000000000001',1);
    raise exception 'B6.10 direct wallet INSERT was accepted';
  exception when insufficient_privilege then null;
  end;
end
$wallet_denials$;

-- A SECURITY DEFINER RPC can still perform the approved wallet + ledger operation.
select public.test_wallet_adjust('10000000-0000-4000-8000-000000000001',10);
reset role;

do $rpc_result$
begin
  if not exists(select 1 from public.business_credit_wallets
    where business_id='10000000-0000-4000-8000-000000000001' and balance_credits=10)
    or not exists(select 1 from public.credit_transactions
      where reference_type='TEST_ADJUSTMENT' and credits=10) then
    raise exception 'B6.10 SECURITY DEFINER wallet RPC did not complete';
  end if;
end
$rpc_result$;

-- Insert a valid source consumption and its matching refund.
insert into public.credit_transactions(wallet_id,type,credits,reference_type,reference_id)
select id,'CONSUMPTION',-5,'PARTNER_AD_CAMPAIGN','30000000-0000-4000-8000-000000000001'
from public.business_credit_wallets where business_id='10000000-0000-4000-8000-000000000001';
insert into public.credit_transactions(wallet_id,type,credits,reference_type,reference_id)
select id,'REFUND',5,'PARTNER_AD_CAMPAIGN','30000000-0000-4000-8000-000000000001'
from public.business_credit_wallets where business_id='10000000-0000-4000-8000-000000000001';

do $refund_denials$
declare v_wallet_id uuid;
begin
  select id into v_wallet_id from public.business_credit_wallets
  where business_id='10000000-0000-4000-8000-000000000001';
  begin
    insert into public.credit_transactions(wallet_id,type,credits,reference_type,reference_id)
    values(v_wallet_id,'REFUND',5,'PARTNER_AD_CAMPAIGN','30000000-0000-4000-8000-000000000001');
    raise exception 'B6.7 duplicate partner refund was accepted';
  exception when unique_violation then null;
  end;
  begin
    insert into public.credit_transactions(wallet_id,type,credits,reference_type,reference_id)
    values(v_wallet_id,'REFUND',3,'PLATFORM_SERVICE_ORDER','30000000-0000-4000-8000-000000000002');
    raise exception 'B6.8 refund without source consumption was accepted';
  exception when raise_exception then
    if sqlerrm not in ('CREDIT_REFUND_SOURCE_NOT_FOUND_OR_MISMATCH','CREDIT_REFUND_SOURCE_NOT_SUPPORTED') then raise; end if;
  end;
  begin
    insert into public.credit_transactions(wallet_id,type,credits,reference_type,reference_id)
    values(v_wallet_id,'REFUND',1,'UNSUPPORTED_REFUND','30000000-0000-4000-8000-000000000003');
    raise exception 'B6.8 unsupported refund source was accepted';
  exception when raise_exception then
    if sqlerrm <> 'CREDIT_REFUND_SOURCE_NOT_SUPPORTED' then raise; end if;
  end;
end
$refund_denials$;

-- Even the table owner cannot rewrite or delete an existing ledger row.
do $immutable$
declare v_id uuid;
begin
  select id into v_id from public.credit_transactions where reference_type='TEST_ADJUSTMENT' limit 1;
  begin
    update public.credit_transactions set credits=999 where id=v_id;
    raise exception 'B6.9 ledger UPDATE was accepted';
  exception when raise_exception then
    if sqlerrm <> 'CREDIT_LEDGER_IMMUTABLE' then raise; end if;
  end;
  begin
    delete from public.credit_transactions where id=v_id;
    raise exception 'B6.9 ledger DELETE was accepted';
  exception when raise_exception then
    if sqlerrm <> 'CREDIT_LEDGER_IMMUTABLE' then raise; end if;
  end;
end
$immutable$;
