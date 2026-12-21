-- Isolated E2E fixture for account-bound partner access claims.
-- The fixture mirrors the current production claim contract; no production data is used.
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end
$roles$;

create schema if not exists auth;
create schema if not exists private;

create table auth.users(
  id uuid primary key,
  email text not null,
  raw_user_meta_data jsonb not null default '{}'::jsonb
);
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;

create table public.profiles(
  id uuid primary key,
  full_name text,
  user_type text not null,
  account_status text not null default 'ACTIVE',
  deactivated_at timestamptz,
  deletion_requested_at timestamptz
);
create table public.partner_accounts(
  id uuid primary key default gen_random_uuid(),
  name text not null,
  operating_model text not null default 'SELF_SERVICE',
  status text not null default 'ACTIVE',
  portal_enabled boolean not null default true
);
create table public.partner_account_members(
  id uuid primary key default gen_random_uuid(),
  account_id uuid not null references public.partner_accounts(id),
  user_id uuid not null references public.profiles(id),
  role text not null,
  active boolean not null default true,
  updated_at timestamptz not null default now(),
  unique(account_id,user_id)
);
create unique index partner_one_active_member_per_account_test_uidx
  on public.partner_account_members(account_id) where active=true;
create unique index partner_one_active_account_per_user_test_uidx
  on public.partner_account_members(user_id) where active=true;

create table private.partner_access_grants(
  id uuid primary key default gen_random_uuid(),
  email text not null,
  token_hash text not null unique,
  status text not null default 'PENDING',
  created_by uuid not null,
  accepted_user_id uuid,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now()+interval '7 days'),
  accepted_at timestamptz,
  account_id uuid references public.partner_accounts(id)
);

insert into auth.users(id,email,raw_user_meta_data) values
 ('20000000-0000-4000-8000-000000000001','valid-a@example.test','{"full_name":"Parceiro A"}'),
 ('20000000-0000-4000-8000-000000000002','wrong-email@example.test','{"full_name":"Email divergente"}'),
 ('20000000-0000-4000-8000-000000000003','already-member@example.test','{"full_name":"Já associado"}'),
 ('20000000-0000-4000-8000-000000000004','disabled@example.test','{"full_name":"Portal suspenso"}'),
 ('20000000-0000-4000-8000-000000000005','occupied@example.test','{"full_name":"Conta ocupada"}'),
 ('20000000-0000-4000-8000-000000000006','inactive@example.test','{"full_name":"Perfil inactivo"}'),
 ('20000000-0000-4000-8000-000000000007','expired@example.test','{"full_name":"Convite expirado"}'),
 ('20000000-0000-4000-8000-000000000008','account-occupied@example.test','{"full_name":"Conta já atribuída"}');

insert into public.profiles(id,full_name,user_type,account_status) values
 ('20000000-0000-4000-8000-000000000003','Já associado','parceiro','ACTIVE'),
 ('20000000-0000-4000-8000-000000000005','Associação histórica inactiva','parceiro','ACTIVE'),
 ('20000000-0000-4000-8000-000000000006','Perfil inactivo','parceiro','SUSPENDED');

insert into public.partner_accounts(id,name,status,portal_enabled) values
 ('10000000-0000-4000-8000-000000000001','Conta A','ACTIVE',true),
 ('10000000-0000-4000-8000-000000000002','Conta B','ACTIVE',true),
 ('10000000-0000-4000-8000-000000000003','Conta C','ACTIVE',false),
 ('10000000-0000-4000-8000-000000000004','Conta D','ACTIVE',true);

insert into public.partner_account_members(account_id,user_id,role,active) values
 ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000003','owner',true),
 ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000005','owner',false);

insert into private.partner_access_grants(email,token_hash,created_by,expires_at,account_id) values
 ('valid-a@example.test',repeat('a',64),gen_random_uuid(),now()+interval '1 day','10000000-0000-4000-8000-000000000001'),
 ('claimed-email@example.test',repeat('b',64),gen_random_uuid(),now()+interval '1 day','10000000-0000-4000-8000-000000000002'),
 ('already-member@example.test',repeat('c',64),gen_random_uuid(),now()+interval '1 day','10000000-0000-4000-8000-000000000004'),
 ('disabled@example.test',repeat('d',64),gen_random_uuid(),now()+interval '1 day','10000000-0000-4000-8000-000000000003'),
 ('account-occupied@example.test',repeat('e',64),gen_random_uuid(),now()+interval '1 day','10000000-0000-4000-8000-000000000002'),
 ('inactive@example.test',repeat('f',64),gen_random_uuid(),now()+interval '1 day','10000000-0000-4000-8000-000000000004'),
 ('expired@example.test',repeat('7',64),gen_random_uuid(),now()-interval '1 day','10000000-0000-4000-8000-000000000004');

-- The real partner_access_claim implementation is applied by CI migrations.

-- Read access is granted only to the disposable test role so assertions can
-- inspect the fixture state after SECURITY DEFINER calls.
grant usage on schema private to authenticated;
grant select on private.partner_access_grants, public.partner_account_members, public.profiles to authenticated;
