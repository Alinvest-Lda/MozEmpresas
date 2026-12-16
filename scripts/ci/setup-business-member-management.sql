\set ON_ERROR_STOP on
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end
$roles$;

create schema if not exists auth;
create schema if not exists private;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;

drop table if exists public.listings cascade;
drop table if exists public.business_invitations cascade;
drop table if exists public.access_audit_log cascade;
drop table if exists public.platform_members cascade;
drop table if exists public.business_members cascade;
drop table if exists public.businesses cascade;

create table public.businesses (
  id uuid primary key,
  owner_id uuid not null,
  archived_at timestamptz,
  updated_at timestamptz not null default now()
);
create table public.business_members (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id),
  user_id uuid not null,
  role text not null,
  created_at timestamptz not null default now(),
  unique (business_id,user_id)
);
create table public.platform_members (
  user_id uuid primary key,
  active boolean not null default true,
  role text not null
);
create table public.business_invitations (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id),
  email text not null,
  role text not null,
  invited_by uuid not null,
  token_hash text not null unique,
  expires_at timestamptz not null default now()+interval '7 days',
  accepted_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.access_audit_log (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  actor_user_id uuid not null,
  target_user_id uuid,
  action text not null,
  role_from text,
  role_to text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create table public.listings (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null
);

create or replace function private.user_managed_business_ids()
returns setof uuid language sql stable security definer set search_path=''
as $$
  select b.id from public.businesses b where b.owner_id=(select auth.uid())
  union
  select bm.business_id from public.business_members bm
  where bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator')
$$;

revoke all on function private.user_managed_business_ids() from public;
grant usage on schema public,auth,private to authenticated;
grant execute on function auth.uid(),private.user_managed_business_ids() to authenticated;
grant select,update,delete on public.business_members to authenticated;
grant select,update on public.businesses to authenticated;
grant select on public.platform_members to authenticated;

alter table public.businesses enable row level security;
alter table public.business_members enable row level security;
create policy members_select_own on public.business_members
for select to authenticated
using (user_id=(select auth.uid()) or business_id in (select private.user_managed_business_ids()));
create policy members_update_managers on public.business_members
for update to authenticated
using (business_id in (select private.user_managed_business_ids()))
with check (business_id in (select private.user_managed_business_ids()));
create policy members_delete_managers on public.business_members
for delete to authenticated
using (role <> 'owner' and business_id in (select private.user_managed_business_ids()));
create policy business_managers_select on public.businesses
for select to authenticated
using (id in (select private.user_managed_business_ids()));
create policy business_managers_update on public.businesses
for update to authenticated
using (id in (select private.user_managed_business_ids()))
with check (id in (select private.user_managed_business_ids()));

insert into public.businesses(id,owner_id) values
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001');
insert into public.business_members(business_id,user_id,role) values
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','owner'),
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000004','admin'),
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000003','operator'),
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000008','member');
