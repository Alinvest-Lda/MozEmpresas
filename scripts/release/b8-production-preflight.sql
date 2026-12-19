\set ON_ERROR_STOP on
begin read only;

do $preflight$
declare
  v_latest text;
  v_required text[] := array[
    '20261216204404'
  ];
  v_version text;
  v_missing text[] := '{}';
  v_bad boolean := false;
begin
  if to_regclass('supabase_migrations.schema_migrations') is null then
    raise exception 'B8_PREFLIGHT: migration history table is missing';
  end if;

  select version into v_latest
  from supabase_migrations.schema_migrations
  order by version desc
  limit 1;

  if v_latest is distinct from '20261216204404' then
    raise exception 'B8_PREFLIGHT: production migration head changed since audit (expected 20261216204404, found %); re-audit before release', v_latest;
  end if;

  foreach v_version in array v_required loop
    if not exists(select 1 from supabase_migrations.schema_migrations where version=v_version) then
      v_missing := array_append(v_missing,v_version);
    end if;
  end loop;
  if cardinality(v_missing)>0 then
    raise exception 'B8_PREFLIGHT: required baseline migration versions missing: %', array_to_string(v_missing,', ');
  end if;

  if exists (
    select 1 from supabase_migrations.schema_migrations
    where version in (
      '20261216181500',
      '20261217100000','20261217153000','20261217160000','20261217170000','20261217180000',
      '20261218010000','20261218020000','20261218030000','20261218040000','20261218050000',
      '20261219060000'
    )
  ) then
    raise exception 'B8_PREFLIGHT: one or more release-target versions already exist in history; inspect partial/manual application before continuing';
  end if;

  if to_regclass('public.businesses') is null
     or to_regclass('public.business_members') is null
     or to_regclass('public.listings') is null
     or to_regclass('public.business_portfolio_media') is null
     or to_regclass('public.listing_attachments') is null
     or to_regclass('public.listing_media') is null
     or to_regclass('public.business_buyer_interests') is null
     or to_regclass('public.business_partner_relationships') is null
     or to_regclass('public.business_promotion_targets') is null
     or to_regclass('public.service_requests') is null
     or to_regclass('public.platform_service_subscriptions') is null
     or to_regclass('public.business_promotions') is null
     or to_regclass('public.advertising_requests') is null
     or to_regclass('public.partner_ad_campaigns') is null
     or to_regclass('public.partner_ad_campaign_status_events') is null
     or to_regclass('public.ad_delivery_events') is null
     or to_regclass('private.mpesa_gateway_config') is null then
    raise exception 'B8_PREFLIGHT: one or more required production tables are missing';
  end if;

  if not exists (
    select 1 from pg_constraint
    where conrelid='public.business_members'::regclass
      and contype='u'
      and replace(pg_get_constraintdef(oid),' ','') ilike '%(business_id,user_id)%'
  ) then
    raise exception 'B8_PREFLIGHT: business_members lacks unique (business_id,user_id) invariant';
  end if;

  if to_regprocedure('public.create_mpesa_platform_service_order(uuid,uuid,uuid,uuid)') is null
     or to_regprocedure('public.purchase_platform_service_with_credits(uuid,uuid,uuid,uuid)') is null
     or to_regprocedure('public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric)') is null
     or to_regprocedure('public.admin_transition_partner_ad_campaign(uuid,text)') is null
     or to_regprocedure('public.is_super_admin()') is null then
    raise exception 'B8_PREFLIGHT: a required source RPC is missing or has an unexpected signature';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname='storage' and tablename='objects'
      and policyname='published listing attachments storage read'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='storage' and tablename='objects'
      and policyname='published opportunity attachments storage read'
  ) then
    raise exception 'B8_PREFLIGHT: expected baseline Storage read policies are missing';
  end if;

  if to_regclass('public.advertising_admin_events') is not null then
    raise exception 'B8_PREFLIGHT: advertising_admin_events already exists; inspect its structure before applying reconciliation';
  end if;

  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='advertising_requests'
      and column_name='payment_method'
  ) then
    execute $sql$select exists (
      select 1 from public.advertising_requests
      where payment_method is not null
        and payment_method not in ('MPESA','BANK_TRANSFER','CASH','OTHER')
    )$sql$ into v_bad;
    if v_bad then
      raise exception 'B8_PREFLIGHT: advertising_requests contains unsupported payment_method values';
    end if;
  end if;

  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='advertising_requests'
      and column_name='paid_amount_mzn'
  ) then
    execute $sql$select exists (
      select 1 from public.advertising_requests
      where paid_amount_mzn is not null and paid_amount_mzn<=0
    )$sql$ into v_bad;
    if v_bad then
      raise exception 'B8_PREFLIGHT: advertising_requests contains non-positive settlement amounts';
    end if;
  end if;

  raise notice 'B8_PREFLIGHT_OK: baseline and required dependencies match the 17-Dec audit';
end
$preflight$;

rollback;
