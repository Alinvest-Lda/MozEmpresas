-- Disposable PostgreSQL fixture for the actual business governance RPCs
-- and the notification trigger attached to their immutable audit records.
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin; end if;
end;
$roles$;

create extension if not exists pgcrypto;
create schema if not exists auth;
create or replace function auth.uid()
returns uuid language sql stable
as $function$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$function$;

create table auth.users (id uuid primary key);
create table public.profiles (
  id uuid primary key references auth.users(id),
  full_name text,
  account_status text not null
);
create table public.platform_members (
  user_id uuid primary key references auth.users(id),
  active boolean not null,
  role text not null
);
create table public.businesses (
  id uuid primary key,
  owner_id uuid not null references auth.users(id),
  name text not null,
  is_public boolean not null default false,
  archived_at timestamptz,
  updated_at timestamptz not null default now()
);
create table public.business_members (
  business_id uuid not null references public.businesses(id),
  user_id uuid not null references auth.users(id),
  role text not null,
  primary key (business_id, user_id)
);
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  type text not null,
  title text not null,
  body text,
  resource_type text,
  resource_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

insert into auth.users(id) values
 ('10000000-0000-4000-8000-000000000001'),
 ('10000000-0000-4000-8000-000000000002'),
 ('10000000-0000-4000-8000-000000000003');
insert into public.profiles(id, full_name, account_status) values
 ('10000000-0000-4000-8000-000000000001','Titular anterior','ACTIVE'),
 ('10000000-0000-4000-8000-000000000002','Novo titular','ACTIVE'),
 ('10000000-0000-4000-8000-000000000003','Administrador','ACTIVE');
insert into public.platform_members(user_id, active, role) values
 ('10000000-0000-4000-8000-000000000003',true,'super_admin');
insert into public.businesses(id, owner_id, name, is_public) values
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','Empresa de Teste',true);
insert into public.business_members(business_id, user_id, role) values
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','owner');
