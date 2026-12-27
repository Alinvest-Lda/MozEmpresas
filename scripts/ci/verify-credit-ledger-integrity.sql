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
    and tgname='credit_transactions_immutable' and not tgisinternal)
    or not exists(select 1 from pg_trigger where tgrelid='public.credit_wallet_adjustment_events'::regclass
    and tgname='credit_wallet_adjustment_events_immutable' and not tgisinternal) then
    raise exception 'B6.8/B6.9/B6.11 append-only triggers missing';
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
  if has_table_privilege('service_role','public.credit_wallet_adjustment_events','UPDATE')
     or has_table_privilege('service_role','public.credit_wallet_adjustment_events','DELETE')
     or has_table_privilege('service_role','public.credit_wallet_adjustment_events','TRUNCATE') then
    raise exception 'B6.11 direct adjustment-event mutation privileges remain';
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


-- Adjustment history is append-only for the table owner and service role.
do $adjustment_history_immutable$
declare v_id uuid;
begin
 select id into v_id from public.credit_wallet_adjustment_events
 where idempotency_key is not null limit 1;
 if v_id is null then raise exception 'B6.11 adjustment event fixture missing'; end if;
 begin
  update public.credit_wallet_adjustment_events set reason='tampered' where id=v_id;
  raise exception 'B6.11 adjustment event UPDATE was accepted';
 exception when check_violation then
  if sqlerrm <> 'CREDIT_WALLET_ADJUSTMENT_EVENT_IMMUTABLE' then raise; end if;
 end;
 begin
  delete from public.credit_wallet_adjustment_events where id=v_id;
  raise exception 'B6.11 adjustment event DELETE was accepted';
 exception when check_violation then
  if sqlerrm <> 'CREDIT_WALLET_ADJUSTMENT_EVENT_IMMUTABLE' then raise; end if;
 end;
end
$adjustment_history_immutable$;

set role service_role;
do $adjustment_service_role_denials$
begin
 begin
  update public.credit_wallet_adjustment_events set reason='service-role tampering';
  raise exception 'B6.11 service role UPDATE was accepted';
 exception when insufficient_privilege then null;
 end;
 begin
  delete from public.credit_wallet_adjustment_events;
  raise exception 'B6.11 service role DELETE was accepted';
 exception when insufficient_privilege then null;
 end;
end
$adjustment_service_role_denials$;
reset role;


-- The administrative wallet adjustment writes its immutable event with the
-- ledger transaction already linked, then remains idempotent on retry.
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000001',false);
set role authenticated;
do $admin_adjustment$
declare
 v_result jsonb;
 v_retry jsonb;
 v_event_id uuid;
 v_wallet_id uuid;
 v_balance integer;
begin
 select id into v_wallet_id from public.business_credit_wallets
 where business_id='10000000-0000-4000-8000-000000000002';
 v_result:=public.admin_adjust_credit_wallet(
   v_wallet_id,7,'Correcção administrativa validada',
   '50000000-0000-4000-8000-000000000001'
 );
 v_event_id:=(v_result->>'adjustment_id')::uuid;
 if coalesce((v_result->>'already_processed')::boolean,true) then
   raise exception 'Admin adjustment unexpectedly reported an initial retry';
 end if;
 if not exists(select 1 from public.credit_wallet_adjustment_events
   where id=v_event_id and transaction_id is not null
     and transaction_id in (select id from public.credit_transactions
       where reference_type='CREDIT_WALLET_ADJUSTMENT' and reference_id=v_event_id)) then
   raise exception 'Admin adjustment event was not linked to its immutable ledger transaction on insert';
 end if;
 select balance_credits into v_balance from public.business_credit_wallets where id=v_wallet_id;
 if v_balance<>32 then raise exception 'Admin adjustment did not update wallet balance exactly once'; end if;

 v_retry:=public.admin_adjust_credit_wallet(
   v_wallet_id,7,'Correcção administrativa validada',
   '50000000-0000-4000-8000-000000000001'
 );
 if not coalesce((v_retry->>'already_processed')::boolean,false) then
   raise exception 'Admin adjustment retry was not idempotent';
 end if;
 select balance_credits into v_balance from public.business_credit_wallets where id=v_wallet_id;
 if v_balance<>32 then raise exception 'Idempotent retry changed wallet balance'; end if;

 begin
   update public.credit_wallet_adjustment_events set reason='tampered' where id=v_event_id;
   raise exception 'Admin adjustment event UPDATE was accepted';
 exception when check_violation then
   if sqlerrm<>'CREDIT_WALLET_ADJUSTMENT_EVENT_IMMUTABLE' then raise; end if;
 end;
end
$admin_adjustment$;

-- A normal authenticated user cannot call the administrative adjustment RPC.
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000099',false);
do $admin_adjustment_denied$
declare v_wallet_id uuid;
begin
 select id into v_wallet_id from public.business_credit_wallets
 where business_id='10000000-0000-4000-8000-000000000002';
 begin
   perform public.admin_adjust_credit_wallet(
     v_wallet_id,3,'Tentativa sem privilégio',
     '50000000-0000-4000-8000-000000000099'
   );
   raise exception 'Non-admin user unexpectedly adjusted the credit wallet';
 exception when insufficient_privilege then
   if sqlerrm<>'FORBIDDEN' then raise; end if;
 end;
end
$admin_adjustment_denied$;
reset role;
