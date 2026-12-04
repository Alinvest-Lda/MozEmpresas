do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end;
$roles$;

create schema if not exists auth;
create schema if not exists storage;
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

create table if not exists auth.users (id uuid primary key);
create or replace function auth.uid()
returns uuid
language sql
stable
as $function$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$function$;

create table public.platform_members (
  user_id uuid primary key references auth.users(id),
  active boolean not null,
  role text not null
);
create table public.public_rate_limits (
  key_hash text primary key,
  window_started_at timestamptz not null,
  request_count integer not null,
  updated_at timestamptz not null default now()
);
create table public.publication_attachments (storage_path text primary key);
create table public.listing_attachments (storage_path text primary key);
create table public.audit_logs (
  id bigserial primary key,
  actor_id uuid,
  action text not null,
  resource_type text not null,
  before_data jsonb,
  after_data jsonb,
  created_at timestamptz not null default now()
);
create table public.profiles (id uuid primary key, full_name text);
create table public.businesses (
  id uuid primary key,
  name text not null,
  owner_id uuid,
  archived_at timestamptz
);
create table public.business_members (
  business_id uuid not null,
  user_id uuid not null,
  role text not null,
  primary key (business_id,user_id)
);
create or replace function public.is_super_admin()
returns boolean language sql stable security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
  select exists(select 1 from public.platform_members pm
    where pm.user_id=auth.uid() and pm.active=true and pm.role='super_admin');
$function$;
grant execute on function public.is_super_admin() to authenticated;

create table public.support_tickets (
  id uuid primary key,
  user_id uuid not null,
  business_id uuid,
  area text not null,
  subject text not null,
  status text not null,
  priority text not null,
  assigned_to uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  closed_at timestamptz
);
create table public.support_ticket_events (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.support_tickets(id) on delete cascade,
  actor_user_id uuid,
  event_type text not null,
  old_status text,
  new_status text,
  old_priority text,
  new_priority text,
  old_assigned_to uuid,
  new_assigned_to uuid,
  action_reason text,
  created_at timestamptz not null default now()
);

grant select on public.support_tickets, public.support_ticket_events to authenticated;

create table public.service_requests (
  id uuid primary key,
  service_id uuid not null,
  requester_user_id uuid not null,
  requester_business_id uuid,
  status text not null,
  requested_price numeric(14,2),
  currency text not null default 'MZN',
  updated_at timestamptz not null default now()
);
create table public.business_admin_audit_log (
  id bigserial primary key,
  business_id uuid not null,
  action text not null,
  old_owner_id uuid,
  new_owner_id uuid,
  reason text not null
);
create table public.notifications (
  id bigserial primary key,
  user_id uuid not null references public.profiles(id),
  type text not null,
  title text not null,
  body text,
  resource_type text,
  resource_id uuid,
  created_at timestamptz not null default now()
);
create table public.service_request_admin_events (
  id uuid primary key default gen_random_uuid(),
  service_request_id uuid not null references public.service_requests(id) on delete cascade,
  actor_user_id uuid references auth.users(id) on delete set null,
  event_type text not null check (event_type in ('STATUS_CHANGED','QUOTE_UPDATED')),
  old_status text,
  new_status text,
  old_requested_price numeric(14,2),
  new_requested_price numeric(14,2),
  action_reason text not null check (length(trim(action_reason)) between 8 and 500),
  created_at timestamptz not null default now()
);
alter table public.service_request_admin_events enable row level security;
grant select on public.service_request_admin_events to authenticated;
create policy service_request_admin_events_test_admin_read
  on public.service_request_admin_events for select to authenticated
  using (exists (
    select 1 from public.platform_members pm
    where pm.user_id = (select auth.uid()) and pm.active = true and pm.role = 'super_admin'
  ));
create table storage.objects (
  bucket_id text not null,
  name text not null,
  created_at timestamptz not null,
  metadata jsonb not null default '{}'::jsonb,
  primary key(bucket_id,name)
);

alter table public.publication_attachments enable row level security;
alter table public.listing_attachments enable row level security;
alter table storage.objects enable row level security;
create policy publication_attachment_fixture_read on public.publication_attachments for select using (true);
create policy listing_attachment_fixture_read on public.listing_attachments for select using (true);

grant usage on schema auth, storage, public to authenticated;
grant execute on function auth.uid() to authenticated;
grant select, delete on storage.objects to authenticated;
grant select on public.platform_members, public.publication_attachments, public.listing_attachments to authenticated;
