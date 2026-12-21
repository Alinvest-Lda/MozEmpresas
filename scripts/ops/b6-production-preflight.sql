-- Read-only production preflight for the MozEmpresas B6 proof and financial-integrity release.
-- This file intentionally contains SELECT statements only. It does not apply migrations,
-- modify migration history, change grants/RLS, upload files, or alter business data.
-- Run against the linked production project only during an explicitly approved release review.

-- 1) Exact migration versions recorded remotely.
with expected(version, migration_name) as (
  values
    ('20261221105000','b6_partner_bank_transfer_proof_upload'),
    ('20261221100000','guard_credit_purchase_manual_settlement'),
    ('20261221120000','b6_require_partner_bank_transfer_proof'),
    ('20261221130000','b6_clear_stale_partner_payment_proof'),
    ('20261221140000','b6_guard_partner_refund_reference_collision'),
    ('20261221150000','b6_reconcile_payment_before_partner_refund'),
    ('20261221160000','b6_partner_refund_ledger_idempotency'),
    ('20261221170000','b6_credit_refund_source_reconciliation'),
    ('20261221180000','b6_credit_ledger_append_only'),
    ('20261221190000','b6_wallet_balance_rpc_only'),
    ('20261221200000','b6_credit_purchase_payment_method_guard'),
    ('20261221210000','b6_mpesa_credit_purchase_end_to_end'),
    ('20261221220000','b6_partner_proof_single_upload_guard')
)
select e.version, e.migration_name, m.name as remote_name,
       (m.version is not null) as recorded_remotely
from expected e
left join supabase_migrations.schema_migrations m on m.version=e.version
order by e.version;

-- B8-T05 is a prerequisite in the integrated release sequence. All six versions
-- must be present before B6 is applied; this query is diagnostic and read-only.
with expected(version) as (
  values
    ('20261219100204'),('20261219110000'),('20261219120000'),
    ('20261219130000'),('20261219140000'),('20261219150000')
)
select e.version, m.version is not null as b8_t05_recorded_before_b6
from expected e
left join supabase_migrations.schema_migrations m on m.version=e.version
order by e.version;

-- 1b) Forward-only private invitation-grants RLS reconciliation.
-- This migration must run after B8-T05 and B6; never replay the historical
-- 20261217190000 migration or repair migration history manually.
select
  exists(select 1 from supabase_migrations.schema_migrations where version='20261221230000')
    as forward_rls_migration_recorded,
  coalesce((select c.relrowsecurity from pg_class c where c.oid='private.partner_access_grants'::regclass),false)
    as partner_grants_rls_enabled,
  (select count(*) from pg_policies where schemaname='private' and tablename='partner_access_grants')
    as partner_grants_policy_count,
  has_table_privilege('anon','private.partner_access_grants','SELECT')
    as anon_direct_select,
  has_table_privilege('authenticated','private.partner_access_grants','SELECT')
    as authenticated_direct_select;

-- 2) Data volume and duplicate-refund preconditions.
select 'partner_ad_payment_orders' as table_name, count(*) as row_count from public.partner_ad_payment_orders
union all select 'partner_ad_payment_adjustments', count(*) from public.partner_ad_payment_adjustments
union all select 'financial_payments', count(*) from public.financial_payments
union all select 'credit_purchase_requests', count(*) from public.credit_purchase_requests
union all select 'credit_payment_events', count(*) from public.credit_payment_events
union all select 'business_credit_wallets', count(*) from public.business_credit_wallets
union all select 'credit_transactions', count(*) from public.credit_transactions;

select 'PARTNER_AD_CAMPAIGN' as refund_reference_type, count(*) as duplicate_reference_groups
from (
  select reference_id from public.credit_transactions
  where reference_type='PARTNER_AD_CAMPAIGN' and type='REFUND' and reference_id is not null
  group by reference_id having count(*)>1
) d
union all
select 'PLATFORM_SERVICE_ORDER', count(*)
from (
  select reference_id from public.credit_transactions
  where reference_type='PLATFORM_SERVICE_ORDER' and type='REFUND' and reference_id is not null
  group by reference_id having count(*)>1
) d
union all
select 'BUSINESS_PROMOTION_CANCEL', count(*)
from (
  select reference_id from public.credit_transactions
  where reference_type='BUSINESS_PROMOTION_CANCEL' and type='REFUND' and reference_id is not null
  group by reference_id having count(*)>1
) d;

-- 3) Proof storage state and schema preconditions.
select
  to_regclass('storage.buckets') is not null as storage_catalog_available,
  exists(select 1 from storage.buckets where id='partner-payment-proofs') as proof_bucket_exists,
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='partner_ad_payment_orders' and column_name='proof_path') as partner_proof_path_exists,
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='partner_ad_payment_orders' and column_name='proof_submitted_at') as partner_proof_timestamp_exists,
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='partner_ad_payment_orders' and column_name='proof_submitted_by') as partner_proof_submitter_exists,
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='partner_ad_payment_orders' and column_name='proof_mime_type') as partner_proof_mime_exists,
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='partner_ad_payment_orders' and column_name='proof_size_bytes') as partner_proof_size_exists,
  exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='partner campaign proof upload') as proof_upload_policy_exists,
  to_regprocedure('public.can_upload_partner_payment_proof(text)') is not null as single_upload_guard_exists;

-- 4) Exact rewrite anchors required by B6.3-B6.6 and B6.11.
with defs as (
  select p.oid::regprocedure::text as signature, pg_get_functiondef(p.oid) as definition
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public'
    and p.proname in (
      'admin_confirm_partner_bank_transfer',
      'admin_issue_partner_ad_payment',
      'admin_cancel_partner_ad_campaign',
      'confirm_mpesa_credit_purchase'
    )
)
select
  (select position($a$if not found or v_order.payment_method<>'BANK_TRANSFER' or v_order.status<>'PENDING' or v_order.financial_payment_id is distinct from p_payment_id or v_order.amount_mzn<>v_payment.amount_mzn then raise exception 'CAMPAIGN_PAYMENT_ORDER_MISMATCH'; end if;$a$ in definition)>0 from defs where signature='admin_confirm_partner_bank_transfer(uuid,text)') as b63_anchor_present,
  (select position($a$external_refund_reference=null,created_by=v_actor,$a$ in definition)>0 from defs where signature='admin_issue_partner_ad_payment(uuid,text,numeric)') as b64_anchor_present,
  (select position($a$if v_reference in (v_order.provider_transaction_id,v_order.payment_reference) then raise exception 'INVALID_EXTERNAL_REFUND_REFERENCE'; end if;$a$ in definition)>0 from defs where signature='admin_cancel_partner_ad_campaign(uuid,text,text)') as b65_anchor_present,
  (select position($a$ v_wallet public.business_credit_wallets%rowtype; v_adjustment uuid; v_reference text:=$a$ in definition)>0 from defs where signature='admin_cancel_partner_ad_campaign(uuid,text,text)') as b66_declaration_anchor_present,
  (select position($a$if not found or v_order.status<>'PAID' then raise exception 'CAMPAIGN_NOT_SETTLED'; end if;$a$ in definition)>0 from defs where signature='admin_cancel_partner_ad_campaign(uuid,text,text)') as b66_payment_anchor_present,
  (select position($a$if not found then raise exception 'PAYMENT_REFERENCE_NOT_FOUND'; end if;$a$ in definition)>0 from defs where signature='confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb)') as b611_anchor_present;

-- 5) Ledger, wallet and credit-purchase controls.
select
  to_regclass('public.credit_purchase_decision_events') is not null as credit_decision_audit_table_exists,
  to_regprocedure('public.guard_credit_refund_source()') is not null as refund_source_guard_exists,
  to_regprocedure('public.prevent_credit_transaction_mutation()') is not null as append_only_guard_exists,
  to_regprocedure('public.begin_mpesa_credit_purchase(uuid,text,text)') is not null as mpesa_begin_rpc_exists,
  to_regprocedure('public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text)') is not null as mpesa_finish_rpc_exists,
  to_regprocedure('public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamp with time zone,jsonb)') is not null as mpesa_reconcile_rpc_exists,
  to_regprocedure('public.admin_list_mpesa_credit_gateway_callbacks(integer)') is not null as callback_admin_rpc_exists,
  has_function_privilege('service_role','public.confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb)','EXECUTE') as service_role_can_confirm_mpesa,
  has_table_privilege('service_role','public.business_credit_wallets','INSERT') as service_role_direct_wallet_insert,
  has_table_privilege('service_role','public.business_credit_wallets','UPDATE') as service_role_direct_wallet_update,
  has_table_privilege('service_role','public.credit_transactions','UPDATE') as service_role_direct_ledger_update,
  has_table_privilege('service_role','public.credit_transactions','DELETE') as service_role_direct_ledger_delete;

-- 6) Trigger presence for the ledger immutability guard.
select c.relname as table_name, t.tgname as trigger_name, p.proname as trigger_function
from pg_trigger t
join pg_class c on c.oid=t.tgrelid
join pg_namespace n on n.oid=c.relnamespace
join pg_proc p on p.oid=t.tgfoid
where n.nspname='public'
  and c.relname='credit_transactions'
  and not t.tgisinternal
order by t.tgname;
