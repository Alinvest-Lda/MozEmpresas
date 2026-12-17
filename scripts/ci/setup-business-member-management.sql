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

-- Keep this fixture aligned with the live schema baseline: businesses.id has a UUID default.
create table public.businesses (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  archived_at timestamptz,
  is_public boolean not null default true,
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
create table public.platform_service_subscriptions (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id)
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
create or replace function public.is_super_admin()
returns boolean language sql stable
as $is_super_admin$
  select exists (
    select 1 from public.platform_members pm
    where pm.user_id=(select auth.uid()) and pm.active=true and pm.role='super_admin'
  )
$is_super_admin$;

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
  owner_id uuid not null,
  business_id uuid references public.businesses(id),
  status text not null default 'PUBLISHED'
);
create table public.business_promotions (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id),
  status text not null default 'PENDING'
);
create table public.business_portfolio_media (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id),
  image_url text not null check (image_url <> 'https://fail.example')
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
grant select on public.businesses to anon;
grant select on public.platform_members to authenticated;
grant select,insert,update,delete on public.listings to authenticated;
grant select on public.listings to anon;
grant select on public.platform_service_subscriptions to authenticated;
grant execute on function public.is_super_admin() to authenticated;
grant select,insert,update,delete on public.business_promotions to authenticated;
grant select,insert,update,delete on public.business_portfolio_media to authenticated;
grant select on public.business_portfolio_media to anon;

alter table public.businesses enable row level security;
alter table public.business_members enable row level security;
alter table public.listings enable row level security;
alter table public.business_promotions enable row level security;
alter table public.business_portfolio_media enable row level security;
alter table public.platform_service_subscriptions enable row level security;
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
create policy businesses_public_read on public.businesses
for select to anon,authenticated
using (archived_at is null and is_public=true);
create policy platform_staff_read_businesses on public.businesses
for select to authenticated
using (exists(select 1 from public.platform_members pm where pm.user_id=(select auth.uid()) and pm.active=true and pm.role='super_admin'));
create policy business_managers_update on public.businesses
for update to authenticated
using (id in (select private.user_managed_business_ids()))
with check (id in (select private.user_managed_business_ids()));
create policy businesses_owner_update on public.businesses
for update to authenticated
using (owner_id=(select auth.uid()))
with check (owner_id=(select auth.uid()));

create policy "published listings are readable" on public.listings
for select to anon,authenticated
using (
  status='PUBLISHED'
  and (
    business_id is null
    or exists(select 1 from public.businesses b where b.id=listings.business_id and b.archived_at is null)
  )
);
create policy "business managers read listings" on public.listings
for select to authenticated
using (
  (business_id is null and owner_id=(select auth.uid()))
  or business_id in (select private.user_managed_business_ids())
);
create policy "platform staff read listings" on public.listings
for select to authenticated
using (
  exists(select 1 from public.platform_members pm
    where pm.user_id=(select auth.uid()) and pm.active=true and pm.role='super_admin')
);
create policy "business managers update listings" on public.listings
for update to authenticated
using (owner_id=(select auth.uid()) or business_id in (select private.user_managed_business_ids()))
with check (business_id is null or business_id in (select private.user_managed_business_ids()));
create policy "business managers delete listings" on public.listings
for delete to authenticated
using (owner_id=(select auth.uid()) or business_id in (select private.user_managed_business_ids()));

create policy "service subscriptions owner read" on public.platform_service_subscriptions
for select to authenticated
using (
  exists(select 1 from public.businesses b
    where b.id=platform_service_subscriptions.business_id and b.owner_id=(select auth.uid()))
  or exists(select 1 from public.business_members bm
    where bm.business_id=platform_service_subscriptions.business_id
      and bm.user_id=(select auth.uid()) and bm.role in ('owner','admin','operator'))
  or public.is_super_admin()
);

create policy "business owners manage portfolio" on public.business_portfolio_media
for all to authenticated
using (exists(select 1 from public.businesses b where b.id=business_id and b.owner_id=(select auth.uid())))
with check (exists(select 1 from public.businesses b where b.id=business_id and b.owner_id=(select auth.uid())));
create policy "public can read business portfolio" on public.business_portfolio_media
for select to anon,authenticated
using (exists(select 1 from public.businesses b where b.id=business_id and b.is_public=true));

insert into public.businesses(id,owner_id,is_public) values
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',true);
insert into public.listings(id,owner_id,business_id,status) values
('30000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','PUBLISHED');
insert into public.platform_service_subscriptions(id,business_id) values
('60000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001');
insert into public.business_promotions(id,business_id,status) values
('40000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','ACTIVE');
insert into public.business_portfolio_media(id,business_id,image_url) values
('50000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','https://example.test/image.jpg');
insert into public.business_members(business_id,user_id,role) values
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','owner'),
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000004','admin'),
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000003','operator'),
('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000008','member');
