-- MozEmpresas B8 production reconciliation gate
-- READ-ONLY SQL. Safe for preflight and postflight inspection.
-- This file contains SELECT statements only: do not add DDL/DML here.
-- Project: zikjvjzbbfzrelbkaaci
--
-- Run section A immediately before an approved release.
-- Run section B only after the approved migrations have been applied.
-- A passing postflight is necessary, not sufficient, for application deployment.

-- ============================================================================
-- A. PREFLIGHT — migration history
-- ============================================================================
select to_regclass('supabase_migrations.schema_migrations') as migration_history_table;

select version, name
from supabase_migrations.schema_migrations
where version >= '20261217000000'
   or name ilike '%b8%'
   or name ilike '%advertising%reconcil%'
order by version;

-- ============================================================================
-- A. PREFLIGHT — required function presence and exact live definitions
-- ============================================================================
select
  p.oid::regprocedure as function_signature,
  pg_get_functiondef(p.oid) as live_definition
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where (n.nspname = 'private' and p.proname in (
         'user_managed_business_ids',
         'user_administered_business_ids'
       ))
   or (n.nspname = 'public' and p.proname in (
         'create_mpesa_platform_service_order',
         'purchase_platform_service_with_credits',
         'create_business_with_owner',
         'update_business_with_portfolio',
         'admin_update_advertising_status',
         'admin_transition_partner_ad_campaign',
         'admin_advertising_delivery_metrics_f377'
       ))
order by n.nspname, p.proname, p.oid::regprocedure::text;

-- ============================================================================
-- A. PREFLIGHT — grants, RLS, policies and triggers
-- ============================================================================
select
  n.nspname as schema_name,
  c.relname as table_name,
  c.relrowsecurity as rls_enabled,
  c.relforcerowsecurity as rls_forced,
  has_table_privilege('anon', c.oid, 'SELECT') as anon_select,
  has_table_privilege('anon', c.oid, 'INSERT') as anon_insert,
  has_table_privilege('authenticated', c.oid, 'SELECT') as authenticated_select,
  has_table_privilege('authenticated', c.oid, 'INSERT') as authenticated_insert,
  has_table_privilege('authenticated', c.oid, 'UPDATE') as authenticated_update,
  has_table_privilege('authenticated', c.oid, 'DELETE') as authenticated_delete
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname in (
    'advertising_admin_events',
    'business_promotions',
    'advertising_requests',
    'ad_delivery_events',
    'partner_ad_campaigns',
    'partner_ad_products'
  )
  and c.relkind in ('r','p')
order by c.relname;

select schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
from pg_policies
where schemaname = 'public'
  and (
    tablename in ('advertising_admin_events','business_promotions',
                  'advertising_requests','listings',
                  'business_portfolio_media','platform_service_subscriptions')
    or policyname in ('businesses_owner_update',
                      'business managers update listings',
                      'business managers delete listings',
                      'business owners manage portfolio',
                      'public can read business portfolio',
                      'service subscriptions owner read',
                      'published listings are readable',
                      'business managers read listings',
                      'platform staff read listings')
  )
order by tablename, policyname;

select
  c.relname as table_name,
  t.tgname as trigger_name,
  pg_get_triggerdef(t.oid, true) as trigger_definition,
  pg_get_function_identity_arguments(t.tgfoid) as trigger_function_arguments,
  p.proname as trigger_function
from pg_trigger t
join pg_class c on c.oid = t.tgrelid
join pg_namespace n on n.oid = c.relnamespace
join pg_proc p on p.oid = t.tgfoid
where not t.tgisinternal
  and n.nspname = 'public'
  and c.relname in ('businesses','business_promotions','advertising_requests')
order by c.relname, t.tgname;

-- ============================================================================
-- A. PREFLIGHT — advertising settlement columns and constraints
-- ============================================================================
select table_name, column_name, data_type, is_nullable
from information_schema.columns
where table_schema = 'public'
  and (
    (table_name = 'business_promotions'
      and column_name in ('payment_reference','paid_at'))
    or
    (table_name = 'advertising_requests'
      and column_name in ('payment_method','payment_reference','paid_amount_mzn',
                          'paid_at','verified_by','bank_transfer_expires_at'))
  )
order by table_name, ordinal_position;

select conrelid::regclass as table_name, conname, pg_get_constraintdef(oid) as definition
from pg_constraint
where conrelid in (
  to_regclass('public.advertising_requests'),
  to_regclass('public.business_promotions')
)
order by conrelid::regclass::text, conname;

-- ============================================================================
-- B. POSTFLIGHT — assertions (each row should return true)
-- ============================================================================
with expected(check_name, passed) as (
  select 'B8-T12: M-Pesa service order RPC exists',
    to_regprocedure('public.create_mpesa_platform_service_order(uuid,uuid,uuid,uuid)') is not null
  union all
  select 'B8-T12: credit service purchase RPC exists',
    to_regprocedure('public.purchase_platform_service_with_credits(uuid,uuid,uuid,uuid)') is not null
  union all
  select 'B8-T13: managed-business helper excludes archived businesses',
    coalesce(position('archived_at' in pg_get_functiondef(
      to_regprocedure('private.user_managed_business_ids()')
    )) > 0, false)
  union all
  select 'B8-T13: administered-business helper excludes archived businesses',
    coalesce(position('archived_at' in pg_get_functiondef(
      to_regprocedure('private.user_administered_business_ids()')
    )) > 0, false)
  union all
  select 'B8-T13: archive/restore guard trigger exists',
    exists (
      select 1 from pg_trigger t
      join pg_class c on c.oid=t.tgrelid
      join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relname='businesses'
        and t.tgname='guard_business_archive_restore_b8_t13'
        and not t.tgisinternal
    )
  union all
  select 'B8-T14: atomic create RPC exists',
    to_regprocedure('public.create_business_with_owner(text,text,text,uuid,text,text,text,text,text,text,boolean)') is not null
  union all
  select 'B8-T14: atomic update RPC exists',
    to_regprocedure('public.update_business_with_portfolio(uuid,text,text,uuid,text,text,text,text,text,text,boolean,jsonb)') is not null
  union all
  select 'B8-T14: create RPC executable by authenticated',
    coalesce(has_function_privilege(
      'authenticated',
      to_regprocedure('public.create_business_with_owner(text,text,text,uuid,text,text,text,text,text,text,boolean)'),
      'EXECUTE'
    ), false)
  union all
  select 'B8-T14: create RPC not executable by anon',
    not coalesce(has_function_privilege(
      'anon',
      to_regprocedure('public.create_business_with_owner(text,text,text,uuid,text,text,text,text,text,text,boolean)'),
      'EXECUTE'
    ), true)
  union all
  select 'B8-T14: update RPC executable by authenticated',
    coalesce(has_function_privilege(
      'authenticated',
      to_regprocedure('public.update_business_with_portfolio(uuid,text,text,uuid,text,text,text,text,text,text,boolean,jsonb)'),
      'EXECUTE'
    ), false)
  union all
  select 'B8-T14: update RPC not executable by anon',
    not coalesce(has_function_privilege(
      'anon',
      to_regprocedure('public.update_business_with_portfolio(uuid,text,text,uuid,text,text,text,text,text,text,boolean,jsonb)'),
      'EXECUTE'
    ), true)
  union all
  select 'B8-T15: listing attachment manager insert uses active-business helper',
    exists (select 1 from pg_policies where schemaname='public'
      and tablename='listing_attachments' and policyname='business managers add listing attachments'
      and with_check ilike '%user_managed_business_ids%')
  union all
  select 'B8-T15: listing attachment manager delete uses active-business helper',
    exists (select 1 from pg_policies where schemaname='public'
      and tablename='listing_attachments' and policyname='business managers delete listing attachments'
      and qual ilike '%user_managed_business_ids%')
  union all
  select 'B8-T15: public attachment reads filter archived businesses',
    exists (select 1 from pg_policies where schemaname='public'
      and tablename='listing_attachments' and policyname='listing attachments published public read'
      and qual ilike '%archived_at%')
  union all
  select 'B8-T15: listing media manager policy uses active-business helper',
    exists (select 1 from pg_policies where schemaname='public'
      and tablename='listing_media' and policyname='listing media managers'
      and qual ilike '%user_managed_business_ids%'
      and with_check ilike '%user_managed_business_ids%')
  union all
  select 'B8-T15: public listing media reads filter archived businesses',
    exists (select 1 from pg_policies where schemaname='public'
      and tablename='listing_media' and policyname='listing media readable'
      and qual ilike '%archived_at%')
  union all
  select 'B8-T15: buyer-interest insert/delete require active businesses',
    (select count(*)=2 from pg_policies where schemaname='public'
      and tablename='business_buyer_interests'
      and policyname in ('buyer interests managers insert','buyer interests managers delete')
      and (coalesce(qual,'')||coalesce(with_check,'')) ilike '%archived_at%')
  union all
  select 'B8-T15: partner relationship mutations require both businesses active',
    exists (select 1 from pg_policies where schemaname='public'
      and tablename='business_partner_relationships' and policyname='partner relationships managers write'
      and (coalesce(qual,'')||coalesce(with_check,'')) ilike '%archived_at%')
  union all
  select 'B8-T15: promotion-target creation requires active business',
    exists (select 1 from pg_policies where schemaname='public'
      and tablename='business_promotion_targets' and policyname='business managers create promotion targets'
      and with_check ilike '%archived_at%')
  union all
  select 'B8-T15: requester service-request creation requires active business',
    exists (select 1 from pg_policies where schemaname='public'
      and tablename='service_requests' and policyname='service requests requester create'
      and with_check ilike '%archived_at%')
  union all
  select 'B8-T15: public listing Storage reads filter archived businesses',
    exists (select 1 from pg_policies where schemaname='storage'
      and tablename='objects' and policyname='published listing attachments storage read'
      and qual ilike '%archived_at%')
  union all
  select 'B8-T15: manager listing Storage reads use active-business helper',
    exists (select 1 from pg_policies where schemaname='storage'
      and tablename='objects' and policyname='listing attachments manager storage read'
      and qual ilike '%user_managed_business_ids%')
  union all
  select 'Advertising: admin event table exists with RLS enabled',
    coalesce((
      select c.relrowsecurity
      from pg_class c
      where c.oid=to_regclass('public.advertising_admin_events')
    ), false)
  union all
  select 'Advertising: admin event table not directly insertable by authenticated',
    not coalesce(has_table_privilege('authenticated',to_regclass('public.advertising_admin_events'),'INSERT'), true)
  union all
  select 'Advertising: event capture trigger for promotions exists',
    exists (
      select 1 from pg_trigger t
      join pg_class c on c.oid=t.tgrelid
      where c.oid=to_regclass('public.business_promotions')
        and t.tgname='business_promotion_admin_status_event'
        and not t.tgisinternal
    )
  union all
  select 'Advertising: event capture trigger for requests exists',
    exists (
      select 1 from pg_trigger t
      where t.tgrelid=to_regclass('public.advertising_requests')
        and t.tgname='advertising_request_admin_status_event'
        and not t.tgisinternal
    )
  union all
  select 'Advertising: status RPC exists',
    to_regprocedure('public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric)') is not null
  union all
  select 'Advertising: partner transition RPC with reason exists',
    to_regprocedure('public.admin_transition_partner_ad_campaign(uuid,text,text)') is not null
  union all
  select 'Advertising: protected delivery metrics RPC exists',
    to_regprocedure('public.admin_advertising_delivery_metrics_f377(uuid[],uuid[])') is not null
)
select check_name, passed
from expected
order by check_name;

-- ============================================================================
-- B. POSTFLIGHT — verify the full live advertising status RPC body.
-- This is a human review gate for the F4.05 24-hour bank-transfer expiry
-- semantics and payment evidence validation; presence alone is not sufficient.
-- ============================================================================
select pg_get_functiondef(
  to_regprocedure('public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric)')
) as admin_advertising_status_live_definition;

-- ============================================================================
-- B. POSTFLIGHT — restricted advertising/payment table privileges
-- Expected: authenticated has SELECT only where deliberately allowed, and no
-- direct INSERT/UPDATE/DELETE on business_promotions or admin event table.
-- ============================================================================
select
  coalesce(has_table_privilege('authenticated',to_regclass('public.business_promotions'),'SELECT'),false) as promotions_select,
  coalesce(has_table_privilege('authenticated',to_regclass('public.business_promotions'),'INSERT'),false) as promotions_insert,
  coalesce(has_table_privilege('authenticated',to_regclass('public.business_promotions'),'UPDATE'),false) as promotions_update,
  coalesce(has_table_privilege('authenticated',to_regclass('public.business_promotions'),'DELETE'),false) as promotions_delete,
  coalesce(has_table_privilege('authenticated',to_regclass('public.advertising_admin_events'),'SELECT'),false) as admin_events_select,
  coalesce(has_table_privilege('authenticated',to_regclass('public.advertising_admin_events'),'INSERT'),false) as admin_events_insert,
  coalesce(has_table_privilege('anon',to_regclass('public.advertising_admin_events'),'SELECT'),false) as anon_events_select;

-- ============================================================================
-- RELEASE DECISION
-- ============================================================================
-- Stop release if any expected postflight boolean is false, if a live function
-- definition differs from the reviewed migration, if RLS/grants differ from
-- the approved model, or if F4.05's 24-hour transfer-expiry semantics are lost.
-- Do not use this script to apply or repair schema. Any repair requires a
-- separately reviewed migration and explicit release authorization.
