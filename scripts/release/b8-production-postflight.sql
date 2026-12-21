\set ON_ERROR_STOP on
begin read only;

do $postflight$
declare
  v_def text;
begin
  if to_regclass('public.advertising_admin_events') is null then
    raise exception 'B8_POSTFLIGHT: advertising_admin_events is missing';
  end if;
  if to_regprocedure('public.create_business_with_owner(text,text,text,uuid,text,text,text,text,text,text,boolean)') is null
     or to_regprocedure('public.update_business_with_portfolio(uuid,text,text,uuid,text,text,text,text,text,text,boolean,jsonb)') is null
     or to_regprocedure('public.archive_business(uuid)') is null
     or to_regprocedure('public.create_commerce_order(uuid,uuid,numeric,text)') is null
     or to_regprocedure('public.owner_change_opportunity_status_f373(uuid,text)') is null
     or to_regprocedure('public.owner_change_listing_status_f375(uuid,public.listing_status)') is null
     or to_regprocedure('public.partner_change_opportunity_status_f372(uuid,text)') is null
     or to_regprocedure('public.partner_change_application_status_f372(uuid,text)') is null then
    raise exception 'B8_POSTFLIGHT: one or more atomic business, commerce, listing or opportunity lifecycle RPCs are missing';
  end if;

  if not has_function_privilege('authenticated','public.partner_change_opportunity_status_f372(uuid,text)','EXECUTE')
     or has_function_privilege('anon','public.partner_change_opportunity_status_f372(uuid,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.partner_change_application_status_f372(uuid,text)','EXECUTE')
     or has_function_privilege('anon','public.partner_change_application_status_f372(uuid,text)','EXECUTE') then
    raise exception 'B8_POSTFLIGHT: partner lifecycle RPC grants are incorrect';
  end if;

  if exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='opportunities'
      and policyname='partner account managers manage opportunities'
  ) or exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='opportunity_applications'
      and policyname='partner managers update opportunity applications'
  ) then
    raise exception 'B8_POSTFLIGHT: legacy direct partner write policy remains active';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='opportunities'
      and policyname='partner owners create opportunities' and cmd='INSERT'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='opportunities'
      and policyname='partner opportunities owner read' and cmd='SELECT'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='opportunity_applications'
      and policyname='partner opportunity applications owner read' and cmd='SELECT'
  ) then
    raise exception 'B8_POSTFLIGHT: partner opportunity owner-only RLS policies are incomplete';
  end if;

  select pg_get_functiondef('public.create_mpesa_platform_service_order(uuid,uuid,uuid,uuid)'::regprocedure) into v_def;
  if position('b.archived_at is null' in lower(v_def))=0 then
    raise exception 'B8_POSTFLIGHT: M-Pesa purchase RPC lacks active-business guard';
  end if;
  select pg_get_functiondef('public.purchase_platform_service_with_credits(uuid,uuid,uuid,uuid)'::regprocedure) into v_def;
  if position('b.archived_at is null' in lower(v_def))=0 then
    raise exception 'B8_POSTFLIGHT: credit purchase RPC lacks active-business guard';
  end if;

  select pg_get_functiondef('private.user_managed_business_ids()'::regprocedure) into v_def;
  if position('archived_at is null' in lower(v_def))=0 then
    raise exception 'B8_POSTFLIGHT: operational business scope includes archived businesses';
  end if;
  select pg_get_functiondef('private.user_administered_business_ids()'::regprocedure) into v_def;
  if position('archived_at is null' in lower(v_def))=0 then
    raise exception 'B8_POSTFLIGHT: administration business scope includes archived businesses';
  end if;

  if not exists(select 1 from pg_trigger where not tgisinternal and tgname='guard_business_archive_restore_b8_t13') then
    raise exception 'B8_POSTFLIGHT: archived business restore guard trigger is missing';
  end if;
  if not exists(select 1 from pg_trigger where not tgisinternal and tgname='business_promotion_admin_status_event') then
    raise exception 'B8_POSTFLIGHT: business promotion status audit trigger is missing';
  end if;
  if not exists(select 1 from pg_trigger where not tgisinternal and tgname='advertising_request_admin_status_event') then
    raise exception 'B8_POSTFLIGHT: advertising request status audit trigger is missing';
  end if;

  if has_table_privilege('authenticated','public.business_promotions','INSERT')
     or has_table_privilege('authenticated','public.business_promotions','UPDATE')
     or has_table_privilege('authenticated','public.business_promotions','DELETE') then
    raise exception 'B8_POSTFLIGHT: authenticated retains direct business promotion DML';
  end if;
  if has_table_privilege('anon','public.advertising_requests','SELECT')
     or has_table_privilege('authenticated','public.advertising_requests','SELECT') then
    raise exception 'B8_POSTFLIGHT: direct advertising request reads are enabled';
  end if;

  if not exists(
    select 1 from pg_policies
    where schemaname='storage' and tablename='objects'
      and policyname='published listing attachments storage read'
      and qual ilike '%archived_at IS NULL%'
  ) or not exists(
    select 1 from pg_policies
    where schemaname='storage' and tablename='objects'
      and policyname='listing attachments uploader storage read'
      and qual ilike '%storage.foldername(name)%'
      and qual ilike '%auth.uid()%'
  ) or not exists(
    select 1 from pg_policies
    where schemaname='storage' and tablename='objects'
      and policyname='published opportunity attachments storage read'
      and qual ilike '%storage.foldername(name)%'
      and qual ilike '%auth.uid()%'
  ) then
    raise exception 'B8_POSTFLIGHT: public Storage isolation or uploader-prefix access is incomplete';
  end if;

  if not exists(
    select 1 from pg_policies where schemaname='public'
      and tablename='listing_attachments'
      and policyname='listing attachments published public read'
      and qual ilike '%archived_at IS NULL%'
  ) or not exists(
    select 1 from pg_policies where schemaname='public'
      and tablename='listing_media'
      and policyname='listing media readable'
      and qual ilike '%archived_at IS NULL%'
  ) then
    raise exception 'B8_POSTFLIGHT: archived listing attachment/media read policies are incomplete';
  end if;

  if not exists(
    select 1 from pg_policies where schemaname='public'
      and tablename='business_buyer_interests'
      and policyname='buyer interests managers insert'
      and with_check ilike '%archived_at IS NULL%'
  ) or not exists(
    select 1 from pg_policies where schemaname='public'
      and tablename='business_partner_relationships'
      and policyname='partner relationships managers write'
      and with_check ilike '%archived_at IS NULL%'
  ) or not exists(
    select 1 from pg_policies where schemaname='public'
      and tablename='business_promotion_targets'
      and policyname='business managers create promotion targets'
      and with_check ilike '%archived_at IS NULL%'
  ) or not exists(
    select 1 from pg_policies where schemaname='public'
      and tablename='service_requests'
      and policyname='service requests requester create'
      and with_check ilike '%archived_at IS NULL%'
  ) then
    raise exception 'B8_POSTFLIGHT: secondary business-operation write boundaries are incomplete';
  end if;

  if not exists(
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='advertising_admin_events' and c.relrowsecurity
  ) then
    raise exception 'B8_POSTFLIGHT: advertising admin event RLS is not enabled';
  end if;
  if to_regprocedure('public.admin_transition_partner_ad_campaign(uuid,text,text)') is null
     or to_regprocedure('public.admin_advertising_delivery_metrics_f377(uuid[],uuid[])') is null then
    raise exception 'B8_POSTFLIGHT: reasoned partner campaign or advertising metrics RPC is missing';
  end if;

  if not exists(
    select 1 from pg_policies
    where schemaname='public' and tablename='business_portfolio_media'
      and policyname='public can read business portfolio'
      and qual ilike '%archived_at IS NULL%'
  ) then
    raise exception 'B8_POSTFLIGHT: public portfolio policy does not exclude archived businesses';
  end if;
  if not exists(
    select 1 from pg_policies
    where schemaname='public' and tablename='listings'
      and policyname='published listings are readable'
      and qual ilike '%archived_at IS NULL%'
  ) then
    raise exception 'B8_POSTFLIGHT: listing read policy does not exclude archived businesses';
  end if;
  if not exists(
    select 1 from pg_policies
    where schemaname='public' and tablename='platform_service_subscriptions'
      and policyname='service subscriptions owner read'
      and qual ilike '%archived_at IS NULL%'
  ) then
    raise exception 'B8_POSTFLIGHT: subscription read policy does not exclude archived businesses';
  end if;

  if not has_function_privilege('authenticated','public.create_business_with_owner(text,text,text,uuid,text,text,text,text,text,text,boolean)','EXECUTE')
     or has_function_privilege('anon','public.create_business_with_owner(text,text,text,uuid,text,text,text,text,text,text,boolean)','EXECUTE')
     or has_function_privilege('service_role','public.create_business_with_owner(text,text,text,uuid,text,text,text,text,text,text,boolean)','EXECUTE') then
    raise exception 'B8_POSTFLIGHT: create-business RPC grants are incorrect';
  end if;
  if not has_function_privilege('authenticated','public.update_business_with_portfolio(uuid,text,text,uuid,text,text,text,text,text,text,boolean,jsonb)','EXECUTE')
     or has_function_privilege('anon','public.update_business_with_portfolio(uuid,text,text,uuid,text,text,text,text,text,text,boolean,jsonb)','EXECUTE')
     or has_function_privilege('service_role','public.update_business_with_portfolio(uuid,text,text,uuid,text,text,text,text,text,text,boolean,jsonb)','EXECUTE') then
    raise exception 'B8_POSTFLIGHT: update-business RPC grants are incorrect';
  end if;

  if exists (
    select 1 from unnest(array[
      '20261216181500','20261217100000','20261217153000','20261217160000',
      '20261217170000','20261217180000','20261218010000','20261218020000',
      '20261218030000','20261218040000','20261218050000','20261219060000'
    ]) as required(version)
    where not exists (
      select 1 from supabase_migrations.schema_migrations m where m.version=required.version
    )
  ) then
    raise exception 'B8_POSTFLIGHT: migration history does not record the complete approved release set';
  end if;

  raise notice 'B8_POSTFLIGHT_OK: business, advertising, RLS, RPC grants and migration history verified';
end
$postflight$;

rollback;
