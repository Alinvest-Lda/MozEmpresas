-- Strict read-only gate for the exact 20-migration B8-T05 + B6 + RLS release.
-- Current production is PARTIALLY migrated: the six B8-T05 SQL files executed,
-- but their remote ledger rows were written with generated timestamps.
-- Run this gate ONLY AFTER official Supabase CLI migration repair has:
--   (1) marked generated versions 20261221172649..20261221172925 reverted;
--   (2) marked original B8-T05 versions 20261219100204..20261219150000 applied.
-- This script does not repair the ledger or apply migrations.
\set ON_ERROR_STOP on
begin read only;

do $release_preflight$
declare
 v_head text;
 v_missing text[];
 v_unexpected text[];
 v_def text;
 v_duplicate_groups integer;
begin
 select max(version) into v_head from supabase_migrations.schema_migrations;
 if v_head is distinct from '20261219150000' then
  raise exception 'RELEASE_PREFLIGHT: unexpected remote head %, expected 20261219150000 after B8-T05 ledger repair',v_head;
 end if;

 with expected(version) as (
  values
   ('20261219100204'),('20261219110000'),('20261219120000'),
   ('20261219130000'),('20261219140000'),('20261219150000')
 )
 select array_agg(version order by version) into v_missing
 from expected e
 where not exists(select 1 from supabase_migrations.schema_migrations m where m.version=e.version);
 if coalesce(cardinality(v_missing),0)>0 then
  raise exception 'RELEASE_PREFLIGHT: original B8-T05 versions missing after repair: %',array_to_string(v_missing,',');
 end if;

 with generated(version) as (
  values
   ('20261221172649'),('20261221172706'),('20261221172722'),
   ('20261221172853'),('20261221172910'),('20261221172925')
 )
 select array_agg(version order by version) into v_unexpected
 from generated g
 where exists(select 1 from supabase_migrations.schema_migrations m where m.version=g.version);
 if coalesce(cardinality(v_unexpected),0)>0 then
  raise exception 'RELEASE_PREFLIGHT: generated B8-T05 ledger versions remain: %',array_to_string(v_unexpected,',');
 end if;

 with expected(version) as (
  values
   ('20261221100000'),('20261221105000'),('20261221120000'),
   ('20261221130000'),('20261221140000'),('20261221150000'),
   ('20261221160000'),('20261221170000'),('20261221180000'),
   ('20261221190000'),('20261221200000'),('20261221210000'),
   ('20261221220000'),('20261221230000')
 )
 select array_agg(version order by version) into v_unexpected
 from expected e
 where exists(select 1 from supabase_migrations.schema_migrations m where m.version=e.version);
 if coalesce(cardinality(v_unexpected),0)>0 then
  raise exception 'RELEASE_PREFLIGHT: B6/RLS target migrations already recorded; inspect before proceeding: %',array_to_string(v_unexpected,',');
 end if;

 -- B8-T05 SQL has executed and its functional effects must still be present.
 if to_regprocedure('public.admin_assign_service_request(uuid,uuid,text)') is null
  or to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text)') is not null
  or to_regprocedure('public.respond_to_service_request(uuid,text)') is null
  or to_regprocedure('public.admin_complete_service_request(uuid,text,text)') is null
  or to_regprocedure('public.admin_update_service_request(uuid,text,numeric,text,timestamptz)') is null
  or to_regclass('public.service_request_deliveries') is null
  or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='service_requests' and column_name='quote_expires_at')
  or (select count(*) from information_schema.columns where table_schema='public' and table_name='service_request_admin_events' and column_name in ('old_quote_expires_at','new_quote_expires_at')) <> 2 then
  raise exception 'RELEASE_PREFLIGHT: B8-T05 effects do not match the executed tranche';
 end if;

 if not exists(select 1 from pg_trigger where tgrelid='public.service_requests'::regclass
   and tgname='trg_capture_service_request_status_event_f372' and not tgisinternal) then
  raise exception 'RELEASE_PREFLIGHT: required service-request history trigger is missing';
 end if;

 -- B6 baseline: dependencies exist, but no B6 proof/RPC/guard effects are present yet.
 if to_regclass('public.partner_ad_payment_orders') is null
  or to_regclass('public.credit_transactions') is null
  or to_regclass('public.credit_purchase_requests') is null
  or to_regclass('public.business_credit_wallets') is null
  or to_regclass('storage.buckets') is null
  or exists(select 1 from information_schema.columns where table_schema='public' and table_name='partner_ad_payment_orders' and column_name='proof_path')
  or exists(select 1 from storage.buckets where id='partner-payment-proofs')
  or to_regprocedure('public.guard_credit_refund_source()') is not null
  or to_regprocedure('public.prevent_credit_transaction_mutation()') is not null
  or to_regprocedure('public.can_upload_partner_payment_proof(text)') is not null
  or to_regprocedure('public.begin_mpesa_credit_purchase(uuid,text,text)') is not null
  or to_regprocedure('public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text)') is not null
  or to_regprocedure('public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamptz,jsonb)') is not null
  or to_regprocedure('public.admin_list_mpesa_credit_gateway_callbacks(integer)') is not null
  or (select count(*) from information_schema.columns where table_schema='public' and table_name='partner_ad_payment_orders' and column_name in ('proof_path','proof_submitted_at','proof_submitted_by','proof_mime_type','proof_size_bytes')) <> 0
  or (select count(*) from information_schema.columns where table_schema='public' and table_name='credit_purchase_requests' and column_name in ('mpesa_msisdn','mpesa_service_provider_code','mpesa_conversation_id','mpesa_attempt_state','mpesa_gateway_response_code','mpesa_gateway_response_desc','mpesa_initiated_at','mpesa_status_checked_at','mpesa_status_check_count')) <> 0
  or exists(select 1 from pg_indexes where schemaname='public' and indexname in ('credit_transactions_partner_campaign_refund_once_uidx','credit_transactions_platform_service_refund_once_uidx','credit_transactions_business_promotion_refund_once_uidx'))
  or exists(select 1 from pg_trigger where not tgisinternal and tgname in ('credit_transactions_refund_source_guard','credit_transactions_immutable')) then
  raise exception 'RELEASE_PREFLIGHT: B6 object state is not the expected unapplied baseline';
 end if;

 if to_regclass('private.mpesa_gateway_callback_events') is null
  or to_regprocedure('public.get_mpesa_gateway_callback_for_reference(text)') is null
  or to_regprocedure('public.mark_mpesa_gateway_callback_reconciled(text)') is null
  or to_regprocedure('public.get_mpesa_gateway_runtime_config()') is null
  or to_regprocedure('public.confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb)') is null
  or to_regprocedure('public.admin_confirm_partner_bank_transfer(uuid,text)') is null
  or to_regprocedure('public.admin_issue_partner_ad_payment(uuid,text,numeric)') is null
  or to_regprocedure('public.admin_cancel_partner_ad_campaign(uuid,text,text)') is null
  or to_regclass('public.credit_purchase_decision_events') is null
  or to_regclass('public.partner_account_members') is null then
  raise exception 'RELEASE_PREFLIGHT: required pre-existing B6 dependencies are missing';
 end if;

 if not has_table_privilege('service_role','public.business_credit_wallets','INSERT')
  or not has_table_privilege('service_role','public.business_credit_wallets','UPDATE')
  or not has_table_privilege('service_role','public.credit_transactions','UPDATE')
  or not has_table_privilege('service_role','public.credit_transactions','DELETE') then
  raise exception 'RELEASE_PREFLIGHT: wallet/ledger privileges differ from the reviewed B6 baseline';
 end if;

 select count(*) into v_duplicate_groups from (
  select reference_id from public.credit_transactions
  where type='REFUND' and reference_type='PARTNER_AD_CAMPAIGN' and reference_id is not null
  group by reference_id having count(*)>1
  union all
  select reference_id from public.credit_transactions
  where type='REFUND' and reference_type='PLATFORM_SERVICE_ORDER' and reference_id is not null
  group by reference_id having count(*)>1
  union all
  select reference_id from public.credit_transactions
  where type='REFUND' and reference_type='BUSINESS_PROMOTION_CANCEL' and reference_id is not null
  group by reference_id having count(*)>1
 ) d;
 if v_duplicate_groups<>0 then
  raise exception 'RELEASE_PREFLIGHT: % duplicate refund groups must be reconciled before migration',v_duplicate_groups;
 end if;

 if to_regclass('private.partner_access_grants') is null
  or (select relrowsecurity from pg_class where oid='private.partner_access_grants'::regclass)
  or exists(select 1 from pg_policies where schemaname='private' and tablename='partner_access_grants')
  or has_table_privilege('anon','private.partner_access_grants','SELECT')
  or has_table_privilege('authenticated','private.partner_access_grants','SELECT') then
  raise exception 'RELEASE_PREFLIGHT: private partner grants baseline differs from reviewed state';
 end if;

 select pg_get_functiondef('public.admin_confirm_partner_bank_transfer(uuid,text)'::regprocedure) into v_def;
 if position($a$if not found or v_order.payment_method<>'BANK_TRANSFER' or v_order.status<>'PENDING' or v_order.financial_payment_id is distinct from p_payment_id or v_order.amount_mzn<>v_payment.amount_mzn then raise exception 'CAMPAIGN_PAYMENT_ORDER_MISMATCH'; end if;$a$ in v_def)=0 then
  raise exception 'RELEASE_PREFLIGHT: B6.3 function rewrite anchor changed';
 end if;
 select pg_get_functiondef('public.admin_issue_partner_ad_payment(uuid,text,numeric)'::regprocedure) into v_def;
 if position($a$external_refund_reference=null,created_by=v_actor,$a$ in v_def)=0 then
  raise exception 'RELEASE_PREFLIGHT: B6.4 function rewrite anchor changed';
 end if;
 select pg_get_functiondef('public.admin_cancel_partner_ad_campaign(uuid,text,text)'::regprocedure) into v_def;
 if position($a$if v_reference in (v_order.provider_transaction_id,v_order.payment_reference) then raise exception 'INVALID_EXTERNAL_REFUND_REFERENCE'; end if;$a$ in v_def)=0
  or position($a$v_wallet public.business_credit_wallets%rowtype; v_adjustment uuid; v_reference text:=$a$ in v_def)=0
  or position($a$if not found or v_order.status<>'PAID' then raise exception 'CAMPAIGN_NOT_SETTLED'; end if;$a$ in v_def)=0 then
  raise exception 'RELEASE_PREFLIGHT: B6.5/B6.6 function rewrite anchors changed';
 end if;
 select pg_get_functiondef('public.confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb)'::regprocedure) into v_def;
 if position($a$if not found then raise exception 'PAYMENT_REFERENCE_NOT_FOUND'; end if;$a$ in v_def)=0 then
  raise exception 'RELEASE_PREFLIGHT: B6.11 function rewrite anchor changed';
 end if;

 raise notice 'RELEASE_PREFLIGHT_OK: repaired B8-T05 ledger, verified B8 effects, B6 dependencies, financial preconditions and SQL rewrite anchors';
end
$release_preflight$;

rollback;
