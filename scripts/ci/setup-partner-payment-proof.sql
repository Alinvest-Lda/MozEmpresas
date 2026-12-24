create schema if not exists auth;
create schema if not exists storage;

do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

create table if not exists auth.users(id uuid primary key);
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create or replace function public.is_super_admin() returns boolean language sql stable as $$
  select auth.uid()='20000000-0000-4000-8000-000000000003'::uuid
$$;
grant execute on function public.is_super_admin() to authenticated;
create table storage.buckets(
  id text primary key,name text not null,public boolean not null default false,
  file_size_limit bigint,allowed_mime_types text[]
);
create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text not null,name text not null);
create or replace function storage.foldername(name text) returns text[] language sql immutable as $$
  select regexp_split_to_array(name,'/')
$$;
create table if not exists public.partner_account_members(account_id uuid not null,user_id uuid not null,active boolean not null default true);
create table public.partner_ad_payment_orders(
  id uuid primary key,account_id uuid not null,payment_method text not null,status text not null
);
alter table public.partner_ad_payment_orders enable row level security;
create policy "partner ad payment order owner read" on public.partner_ad_payment_orders
for select to authenticated using (
  exists(select 1 from public.partner_account_members m where m.account_id=partner_ad_payment_orders.account_id and m.user_id=auth.uid() and m.active)
);
alter table storage.objects enable row level security;
grant usage on schema auth,storage,public to authenticated;
grant execute on function auth.uid() to authenticated;
grant execute on function storage.foldername(text) to authenticated;
grant select on public.partner_ad_payment_orders,public.partner_account_members to authenticated;
grant insert,select,delete on storage.objects to authenticated;
