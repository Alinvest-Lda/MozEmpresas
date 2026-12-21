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

create or replace function public.partner_access_claim(p_token_hash text,p_user_id uuid)
returns boolean language plpgsql security definer
set search_path=public,private,auth,pg_temp as $function$
declare
  v_email text;
  v_name text;
  v_account uuid;
  v_grant_account uuid;
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then
    raise exception 'FORBIDDEN';
  end if;

  select g.email,g.account_id into v_email,v_grant_account
  from private.partner_access_grants g
  where g.token_hash=p_token_hash and g.status='PENDING' and g.expires_at>now()
  for update;

  if v_email is null then raise exception 'INVALID_OR_EXPIRED_ACCESS'; end if;

  if not exists(select 1 from auth.users u where u.id=p_user_id and lower(u.email)=lower(v_email)) then
    raise exception 'EMAIL_MISMATCH';
  end if;

  if exists(
    select 1 from public.profiles p
    where p.id=p_user_id and (
      p.account_status <> 'ACTIVE'
      or p.deactivated_at is not null
      or p.deletion_requested_at is not null
    )
  ) then
    raise exception 'PARTNER_PROFILE_INACTIVE';
  end if;

  select coalesce(nullif(trim(u.raw_user_meta_data->>'full_name'),''),split_part(u.email,'@',1))
  into v_name from auth.users u where u.id=p_user_id;

  insert into public.profiles(id,full_name,user_type)
  values(p_user_id,v_name,'parceiro')
  on conflict(id) do update set user_type='parceiro',full_name=excluded.full_name;

  if v_grant_account is not null then
    select a.id into v_account from public.partner_accounts a
    where a.id=v_grant_account and a.status='ACTIVE' and a.portal_enabled=true
    for update;
    if v_account is null then raise exception 'PARTNER_PORTAL_DISABLED_OR_UNAVAILABLE'; end if;

    if exists(select 1 from public.partner_account_members m where m.user_id=p_user_id and m.active=true) then
      raise exception 'PARTNER_USER_ALREADY_ASSIGNED';
    end if;
    if exists(select 1 from public.partner_account_members m where m.account_id=v_account and m.active=true) then
      raise exception 'PARTNER_ACCOUNT_ALREADY_ASSIGNED';
    end if;

    insert into public.partner_account_members(account_id,user_id,role,active)
    values(v_account,p_user_id,'owner',true)
    on conflict(account_id,user_id) do update set role='owner',active=true,updated_at=now();
  else
    select m.account_id into v_account from public.partner_account_members m
    where m.user_id=p_user_id and m.active=true limit 1;
    if v_account is null then
      insert into public.partner_accounts(name,operating_model,portal_enabled)
      values(v_name,'SELF_SERVICE',true) returning id into v_account;
      insert into public.partner_account_members(account_id,user_id,role,active)
      values(v_account,p_user_id,'owner',true);
    end if;
  end if;

  update private.partner_access_grants
  set status='ACCEPTED',accepted_user_id=p_user_id,accepted_at=now()
  where token_hash=p_token_hash and status='PENDING';

  return true;
end;
$function$;

revoke all on function public.partner_access_claim(text,uuid) from public,anon;
grant usage on schema auth,private,public to authenticated;
grant execute on function auth.uid() to authenticated;
grant execute on function public.partner_access_claim(text,uuid) to authenticated;

-- Read access is granted only to the disposable test role so assertions can
-- inspect the fixture state after SECURITY DEFINER calls.
grant select on private.partner_access_grants, public.partner_account_members, public.profiles to authenticated;
