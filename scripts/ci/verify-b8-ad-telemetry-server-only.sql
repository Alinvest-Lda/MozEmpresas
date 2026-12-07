\set ON_ERROR_STOP on

do $direct_access$
begin
  if has_table_privilege('anon','public.ad_delivery_events','INSERT')
     or has_table_privilege('authenticated','public.ad_delivery_events','INSERT')
     or has_table_privilege('anon','public.ad_visitor_profiles','UPDATE')
     or has_table_privilege('authenticated','public.ad_visitor_profiles','UPDATE')
     or has_table_privilege('anon','public.ad_impressions','INSERT')
     or has_table_privilege('authenticated','public.ad_impressions','UPDATE')
     or has_table_privilege('anon','public.ad_interest_events','INSERT')
     or has_table_privilege('authenticated','public.ad_interest_events','DELETE') then
    raise exception 'ASSERTION_FAILED: direct ad telemetry table privileges remain';
  end if;
  if exists (
    select 1 from pg_policies
    where schemaname='public'
      and tablename in ('ad_delivery_events','ad_impressions','ad_interest_events','ad_visitor_profiles')
  ) then
    raise exception 'ASSERTION_FAILED: legacy public ad telemetry policies remain';
  end if;
  if has_table_privilege('anon','public.platform_conversion_events','INSERT') = false
     or has_table_privilege('authenticated','public.platform_conversion_events','INSERT') = false
     or has_table_privilege('anon','public.platform_conversion_events','UPDATE')
     or has_table_privilege('authenticated','public.platform_conversion_events','DELETE') then
    raise exception 'ASSERTION_FAILED: conversion event client grants do not match insert-only use';
  end if;
  if has_function_privilege('anon','public.test_record_ad_delivery_event(text)','EXECUTE')
     or has_function_privilege('authenticated','public.test_record_ad_visitor_profile(text)','EXECUTE')
     or not has_function_privilege('service_role','public.test_record_ad_delivery_event(text)','EXECUTE')
     or not has_function_privilege('service_role','public.test_record_ad_visitor_profile(text)','EXECUTE') then
    raise exception 'ASSERTION_FAILED: server-only telemetry function boundary is incorrect';
  end if;
end
$direct_access$;

-- Client-generated conversion tracking remains insertable.
set role anon;
insert into public.platform_conversion_events(visitor_key,event_type)
values('visitor-key-123456789','PROFILE_VIEW');
reset role;

-- The SECURITY DEFINER server path still records telemetry after direct table
-- grants have been removed from API roles.
set role service_role;
select public.test_record_ad_delivery_event('server-visitor-key-123456');
select public.test_record_ad_visitor_profile('server-visitor-key-123456');
reset role;

do $stored_events$
begin
  if (select count(*) from public.ad_delivery_events) <> 1
     or (select count(*) from public.ad_visitor_profiles) <> 1
     or (select count(*) from public.platform_conversion_events) <> 1 then
    raise exception 'ASSERTION_FAILED: server/client telemetry write paths did not persist';
  end if;
end
$stored_events$;
