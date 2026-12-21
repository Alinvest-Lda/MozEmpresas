-- Read-only postflight for B6.1-B6.13 and forward-only private grants RLS hardening.
-- Run statement-by-statement after the approved migration sequence. No writes.
\set ON_ERROR_STOP on
begin read only;

do $b6_postflight$
declare
  v_missing text[];
begin
  with expected(version) as (
    values
      ('20261221100000'),('20261221105000'),('20261221120000'),
      ('20261221130000'),('20261221140000'),('20261221150000'),
      ('20261221160000'),('20261221170000'),('20261221180000'),
      ('20261221190000'),('20261221200000'),('20261221210000'),
      ('20261221220000'),('20261221230000')
  )
  select array_agg(e.version order by e.version) into v_missing
  from expected e
  where not exists (
    select 1 from supabase_migrations.schema_migrations m where m.version=e.version
  );
  if coalesce(cardinality(v_missing),0)>0 then
    raise exception 'B6_POSTFLIGHT: migration versions missing: %',array_to_string(v_missing,',');
  end if;

  if not exists (
      select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='private' and c.relname='partner_access_grants'
        and c.relrowsecurity=true and c.relforcerowsecurity=false
    )
    or exists(select 1 from pg_policies where schemaname='private'
      and tablename='partner_access_grants')
    or has_table_privilege('anon','private.partner_access_grants','SELECT')
    or has_table_privilege('anon','private.partner_access_grants','INSERT')
    or has_table_privilege('anon','private.partner_access_grants','UPDATE')
    or has_table_privilege('anon','private.partner_access_grants','DELETE')
    or has_table_privilege('authenticated','private.partner_access_grants','SELECT')
    or has_table_privilege('authenticated','private.partner_access_grants','INSERT')
    or has_table_privilege('authenticated','private.partner_access_grants','UPDATE')
    or has_table_privilege('authenticated','private.partner_access_grants','DELETE') then
    raise exception 'B6_POSTFLIGHT: private partner grants RLS or direct client privilege invariant failed';
  end if;

  if not exists(select 1 from storage.buckets where id='partner-payment-proofs' and public=false
      and file_size_limit=10485760) then
    raise exception 'B6_POSTFLIGHT: private partner proof bucket missing or misconfigured';
  end if;
  if not exists(select 1 from information_schema.columns where table_schema='public'
      and table_name='partner_ad_payment_orders' and column_name='proof_path')
     or not exists(select 1 from information_schema.columns where table_schema='public'
      and table_name='partner_ad_payment_orders' and column_name='proof_submitted_at')
     or not exists(select 1 from information_schema.columns where table_schema='public'
      and table_name='partner_ad_payment_orders' and column_name='proof_submitted_by')
     or not exists(select 1 from information_schema.columns where table_schema='public'
      and table_name='partner_ad_payment_orders' and column_name='proof_mime_type')
     or not exists(select 1 from information_schema.columns where table_schema='public'
      and table_name='partner_ad_payment_orders' and column_name='proof_size_bytes') then
    raise exception 'B6_POSTFLIGHT: partner proof metadata columns are incomplete';
  end if;
  if not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects'
      and policyname='partner campaign proof upload' and cmd='INSERT' and with_check ilike '%can_upload_partner_payment_proof%')
     or not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects'
      and policyname='partner campaign proof read' and cmd='SELECT' and qual ilike '%partner_account_members%' and qual ilike '%active%')
     or not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects'
      and policyname='partner campaign proof orphan delete' and cmd='DELETE' and qual ilike '%not exists%') then
    raise exception 'B6_POSTFLIGHT: partner proof Storage policies are incomplete';
  end if;
  if to_regprocedure('public.can_upload_partner_payment_proof(text)') is null
     or not has_function_privilege('authenticated','public.can_upload_partner_payment_proof(text)','EXECUTE')
     or has_function_privilege('anon','public.can_upload_partner_payment_proof(text)','EXECUTE')
     or not exists(select 1 from pg_indexes where schemaname='public'
       and indexname='partner_ad_payment_orders_proof_path_unique')
     or not exists(select 1 from pg_constraint where conrelid='public.partner_ad_payment_orders'::regclass
       and conname='partner_ad_payment_orders_proof_metadata_check') then
    raise exception 'B6_POSTFLIGHT: single-upload guard, grants or proof metadata constraints are incomplete';
  end if;

  if to_regprocedure('public.guard_credit_refund_source()') is null
     or to_regprocedure('public.prevent_credit_transaction_mutation()') is null
     or not exists(select 1 from pg_trigger where not tgisinternal
       and tgname='credit_transactions_refund_source_guard')
     or not exists(select 1 from pg_trigger where not tgisinternal
       and tgname='credit_transactions_immutable') then
    raise exception 'B6_POSTFLIGHT: ledger integrity trigger/function missing';
  end if;
  if not exists(select 1 from pg_indexes where schemaname='public'
      and indexname='credit_transactions_partner_campaign_refund_once_uidx')
     or not exists(select 1 from pg_indexes where schemaname='public'
      and indexname='credit_transactions_platform_service_refund_once_uidx')
     or not exists(select 1 from pg_indexes where schemaname='public'
      and indexname='credit_transactions_business_promotion_refund_once_uidx') then
    raise exception 'B6_POSTFLIGHT: refund idempotency indexes incomplete';
  end if;

  if has_table_privilege('service_role','public.business_credit_wallets','INSERT')
     or has_table_privilege('service_role','public.business_credit_wallets','UPDATE')
     or has_table_privilege('service_role','public.business_credit_wallets','DELETE')
     or has_table_privilege('service_role','public.business_credit_wallets','TRUNCATE')
     or has_table_privilege('service_role','public.credit_transactions','UPDATE')
     or has_table_privilege('service_role','public.credit_transactions','DELETE')
     or has_table_privilege('service_role','public.credit_transactions','TRUNCATE') then
    raise exception 'B6_POSTFLIGHT: direct service_role wallet/ledger mutation privilege remains';
  end if;

  if to_regprocedure('public.begin_mpesa_credit_purchase(uuid,text,text)') is null
     or to_regprocedure('public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text)') is null
     or to_regprocedure('public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamptz,jsonb)') is null
     or to_regprocedure('public.admin_list_mpesa_credit_gateway_callbacks(integer)') is null then
    raise exception 'B6_POSTFLIGHT: credit purchase lifecycle RPCs are incomplete';
  end if;
  if has_function_privilege('anon','public.begin_mpesa_credit_purchase(uuid,text,text)','EXECUTE')
     or has_function_privilege('authenticated','public.begin_mpesa_credit_purchase(uuid,text,text)','EXECUTE')
     or not has_function_privilege('service_role','public.begin_mpesa_credit_purchase(uuid,text,text)','EXECUTE')
     or has_function_privilege('anon','public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamptz,jsonb)','EXECUTE')
     or has_function_privilege('authenticated','public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamptz,jsonb)','EXECUTE')
     or not has_function_privilege('service_role','public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamptz,jsonb)','EXECUTE')
     or has_function_privilege('anon','public.confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb)','EXECUTE')
     or has_function_privilege('authenticated','public.confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb)','EXECUTE')
     or not has_function_privilege('service_role','public.confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb)','EXECUTE') then
    raise exception 'B6_POSTFLIGHT: M-Pesa credit settlement RPC grants are incorrect';
  end if;

  raise notice 'B6_POSTFLIGHT_OK: migrations, private grants RLS, proof storage, ledger immutability, wallet privileges and credit settlement RPC grants verified';
end
$b6_postflight$;

select version,name
from supabase_migrations.schema_migrations
where version in (
 '20261221100000','20261221105000','20261221120000','20261221130000',
 '20261221140000','20261221150000','20261221160000','20261221170000',
 '20261221180000','20261221190000','20261221200000','20261221210000','20261221220000','20261221230000'
)
order by version;

rollback;
