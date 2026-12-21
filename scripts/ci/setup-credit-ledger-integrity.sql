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
