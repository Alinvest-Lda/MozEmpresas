\set ON_ERROR_STOP on
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to anon,authenticated;
grant execute on function auth.uid() to anon,authenticated;

create table public.ad_delivery_events(id uuid primary key default gen_random_uuid(),visitor_key text,event_type text);
create table public.ad_impressions(id uuid primary key default gen_random_uuid(),visitor_id text);
create table public.ad_interest_events(id uuid primary key default gen_random_uuid(),visitor_id text);
create table public.ad_visitor_profiles(visitor_key text primary key,user_id uuid,interests jsonb default '{}'::jsonb);
create table public.platform_conversion_events(id uuid primary key default gen_random_uuid(),user_id uuid,visitor_key text not null,event_type text not null);

alter table public.ad_delivery_events enable row level security;
alter table public.ad_impressions enable row level security;
alter table public.ad_interest_events enable row level security;
alter table public.ad_visitor_profiles enable row level security;
alter table public.platform_conversion_events enable row level security;

grant all on public.ad_delivery_events,public.ad_impressions,public.ad_interest_events,
  public.ad_visitor_profiles,public.platform_conversion_events to anon,authenticated,service_role;

create policy ad_delivery_events_insert on public.ad_delivery_events for insert to anon,authenticated with check (true);
create policy ad_impressions_public_insert on public.ad_impressions for insert to anon,authenticated with check (true);
create policy ad_impressions_public_update on public.ad_impressions for update to anon,authenticated using (true) with check (true);
create policy ad_interest_events_public_insert on public.ad_interest_events for insert to anon,authenticated with check (true);
create policy ad_visitor_profiles_insert on public.ad_visitor_profiles for insert to anon,authenticated with check (user_id is null or user_id=(select auth.uid()));
create policy ad_visitor_profiles_update on public.ad_visitor_profiles for update to anon,authenticated using (user_id is null or user_id=(select auth.uid())) with check (user_id is null or user_id=(select auth.uid()));
create policy conversion_events_insert on public.platform_conversion_events for insert to anon,authenticated with check (user_id is null or user_id=(select auth.uid()));

create or replace function public.test_record_ad_delivery_event(p_key text)
returns void language sql security definer set search_path=pg_catalog,public,pg_temp
as $$ insert into public.ad_delivery_events(visitor_key,event_type) values(p_key,'IMPRESSION') $$;
create or replace function public.test_record_ad_visitor_profile(p_key text)
returns void language sql security definer set search_path=pg_catalog,public,pg_temp
as $$ insert into public.ad_visitor_profiles(visitor_key,interests) values(p_key,'{}'::jsonb) $$;
revoke all on function public.test_record_ad_delivery_event(text) from public,anon,authenticated;
revoke all on function public.test_record_ad_visitor_profile(text) from public,anon,authenticated;
grant execute on function public.test_record_ad_delivery_event(text) to service_role;
grant execute on function public.test_record_ad_visitor_profile(text) to service_role;
