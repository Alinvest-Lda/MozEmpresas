-- Minimal production-shaped fixture for the B8 advertising reconciliation migration.
-- The audit table and its policy intentionally exist already (F3.66/F3.67 baseline).
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;

create schema if not exists auth;
create table if not exists auth.users(id uuid primary key);
create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;

create table if not exists public.platform_members(
  user_id uuid primary key references auth.users(id),
  role text not null,
  active boolean not null default true
);
alter table public.platform_members add column if not exists user_id uuid;
alter table public.platform_members add column if not exists role text;
alter table public.platform_members add column if not exists active boolean not null default true;
create or replace function public.is_super_admin()
returns boolean language sql stable security definer
set search_path=pg_catalog,public,pg_temp
as $$ select exists(select 1 from public.platform_members pm where pm.user_id=auth.uid() and pm.active and pm.role='super_admin') $$;

create table if not exists public.business_promotions(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  status text not null,
  payment_method text,
  credits_charged integer,
  starts_at timestamptz,
  ends_at timestamptz,
  price_mzn numeric(14,2),
  updated_at timestamptz not null default now()
);
alter table public.business_promotions add column if not exists updated_at timestamptz not null default now();
alter table public.business_promotions drop constraint if exists business_promotions_payment_method_check;
alter table public.business_promotions add constraint business_promotions_payment_method_check
  check(payment_method is null or payment_method in ('DIRECT','CREDITS','MPESA'));
create table if not exists public.advertising_requests(
  id uuid primary key default gen_random_uuid(),
  business_id uuid,
  status text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.advertising_requests add column if not exists created_at timestamptz not null default now();
alter table public.advertising_requests add column if not exists updated_at timestamptz not null default now();
create table public.partner_ad_campaigns(
  id uuid primary key default gen_random_uuid(),
  account_id uuid not null,
  status text not null,
  ends_at timestamptz,
  updated_at timestamptz not null default now()
);
create table public.partner_ad_campaign_status_events(
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null,
  account_id uuid not null,
  old_status text,
  new_status text not null,
  event_type text not null,
  actor_user_id uuid,
  created_at timestamptz not null default now()
);
create table public.partner_ad_payment_orders(
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null,
  status text not null,
  created_at timestamptz not null default now()
);
create table public.ad_delivery_events(
  id uuid primary key default gen_random_uuid(),
  campaign_source text not null,
  campaign_id uuid not null,
  event_type text not null,
  created_at timestamptz not null default now()
);

create table public.advertising_admin_events(
  id uuid primary key default gen_random_uuid(),
  entity_type text not null check(entity_type in ('BUSINESS_PROMOTION','ADVERTISING_REQUEST')),
  entity_id uuid not null,
  actor_user_id uuid references auth.users(id) on delete set null,
  old_status text not null,
  new_status text not null,
  action_reason text not null check(length(trim(action_reason)) between 8 and 500),
  created_at timestamptz not null default now()
);
alter table public.advertising_admin_events enable row level security;
revoke all on public.advertising_admin_events from public,anon,authenticated;
grant select on public.advertising_admin_events to authenticated;
create policy "advertising admin events super admin read"
on public.advertising_admin_events for select to authenticated
using(exists(select 1 from public.platform_members pm where pm.user_id=(select auth.uid()) and pm.active=true and pm.role='super_admin'));

create or replace function public.record_partner_ad_campaign_status_event()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $$
begin
  if tg_op='INSERT' then
    insert into public.partner_ad_campaign_status_events(campaign_id,account_id,old_status,new_status,event_type,actor_user_id)
    values(new.id,new.account_id,null,new.status,'CREATED',auth.uid());
  elsif old.status is distinct from new.status then
    insert into public.partner_ad_campaign_status_events(campaign_id,account_id,old_status,new_status,event_type,actor_user_id)
    values(new.id,new.account_id,old.status,new.status,'STATUS_CHANGED',auth.uid());
  end if;
  return new;
end;
$$;
create trigger partner_ad_campaign_status_event_capture
after insert or update of status on public.partner_ad_campaigns
for each row execute function public.record_partner_ad_campaign_status_event();
