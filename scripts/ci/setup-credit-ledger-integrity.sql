create extension if not exists pgcrypto;
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

create table public.business_credit_wallets(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null unique,
  balance_credits integer not null default 0,
  updated_at timestamptz not null default now()
);
create table public.credit_transactions(
  id uuid primary key default gen_random_uuid(),
  wallet_id uuid not null,
  package_id uuid,
  type text not null,
  credits integer not null,
  amount_mzn numeric(14,2),
  reference_type text,
  reference_id uuid,
  description text,
  created_at timestamptz not null default now()
);
grant usage on schema public to service_role;
grant select,insert,update,delete,truncate on public.business_credit_wallets to service_role;
grant select,insert,update,delete,truncate on public.credit_transactions to service_role;

create or replace function public.test_wallet_adjust(p_business_id uuid,p_delta integer)
returns void language plpgsql security definer
set search_path=public,pg_temp
as $function$
declare v_wallet_id uuid;
begin
  insert into public.business_credit_wallets(business_id,balance_credits)
  values(p_business_id,0) on conflict(business_id) do nothing;
  select id into v_wallet_id from public.business_credit_wallets where business_id=p_business_id for update;
  update public.business_credit_wallets
  set balance_credits=balance_credits+p_delta,updated_at=now()
  where id=v_wallet_id;
  insert into public.credit_transactions(wallet_id,type,credits,reference_type,reference_id,description)
  values(v_wallet_id,'ADJUSTMENT',p_delta,'TEST_ADJUSTMENT',gen_random_uuid(),'Isolated RPC boundary test');
end
$function$;
grant execute on function public.test_wallet_adjust(uuid,integer) to service_role;

-- Minimal append-only audit tables required by the shared hardening migration.
create table public.account_admin_audit_log(id uuid primary key default gen_random_uuid());
create table public.business_admin_audit_log(id uuid primary key default gen_random_uuid());
create table public.financial_audit_issue_action_history(id uuid primary key default gen_random_uuid());
create table public.partner_documents(id uuid primary key default gen_random_uuid());
create table public.partner_operational_audit(id uuid primary key default gen_random_uuid());
create table public.partner_relationship_audit(id uuid primary key default gen_random_uuid());
create table public.platform_staff_audit_log(id uuid primary key default gen_random_uuid());
create table public.credit_wallet_adjustment_events(
 id uuid primary key default gen_random_uuid(),
 idempotency_key uuid not null,
 wallet_id uuid not null,
 business_id uuid not null,
 actor_user_id uuid not null,
 delta_credits integer not null,
 reason text not null,
 balance_before integer not null,
 balance_after integer not null,
 transaction_id uuid,
 created_at timestamptz not null default now()
);
grant select,insert,update,delete,truncate on
 public.account_admin_audit_log,public.business_admin_audit_log,
 public.financial_audit_issue_action_history,public.partner_documents,
 public.partner_operational_audit,public.partner_relationship_audit,
 public.platform_staff_audit_log,public.credit_wallet_adjustment_events
to service_role;
insert into public.credit_wallet_adjustment_events(
 idempotency_key,wallet_id,business_id,actor_user_id,delta_credits,reason,balance_before,balance_after
) values (
 '30000000-0000-4000-8000-000000000001',
 '30000000-0000-4000-8000-000000000002',
 '30000000-0000-4000-8000-000000000003',
 '30000000-0000-4000-8000-000000000004',
 10,'fixture event for append-only test',0,10
);


-- Minimal identity and staff fixtures for the administrative wallet adjustment RPC.
create schema if not exists auth;
create table auth.users(id uuid primary key,email text not null);
create or replace function auth.uid() returns uuid language sql stable as $function$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $function$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;
create table public.platform_members(user_id uuid primary key references auth.users(id),active boolean not null default true,role text not null);
create table public.businesses(id uuid primary key);
insert into auth.users(id,email) values ('40000000-0000-4000-8000-000000000001','ci-super-admin@example.invalid');
insert into public.platform_members(user_id,active,role) values ('40000000-0000-4000-8000-000000000001',true,'super_admin');
insert into public.businesses(id) values ('10000000-0000-4000-8000-000000000002');
insert into public.business_credit_wallets(business_id,balance_credits) values ('10000000-0000-4000-8000-000000000002',25);

grant select on public.business_credit_wallets,public.credit_wallet_adjustment_events,public.credit_transactions to authenticated;

create or replace function public.admin_adjust_credit_wallet(p_wallet_id uuid,p_delta_credits integer,p_reason text,p_idempotency_key uuid)
returns jsonb language sql security definer set search_path=public,pg_temp as $function$ select '{}'::jsonb $function$;
