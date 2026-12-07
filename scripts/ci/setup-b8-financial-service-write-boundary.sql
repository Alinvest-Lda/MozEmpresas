\set ON_ERROR_STOP on
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.business_credit_wallets(
  id uuid primary key,
  business_id uuid not null,
  credits_balance integer not null default 0
);
create table public.credit_transactions(
  id uuid primary key default gen_random_uuid(),
  wallet_id uuid not null,
  delta_credits integer not null,
  reason text not null
);
create table public.platform_members(
  user_id uuid primary key,
  active boolean not null,
  role text not null
);
create table public.platform_service_orders(
  id uuid primary key default gen_random_uuid(),
  requester_user_id uuid not null,
  status text not null default 'PENDING'
);
create table public.service_requests(
  id uuid primary key default gen_random_uuid(),
  requester_user_id uuid not null,
  status text not null default 'REQUESTED',
  requested_price numeric,
  assigned_to uuid
);
create table public.platform_service_subscriptions(
  id uuid primary key,
  service_id uuid not null,
  business_id uuid not null,
  current_order_id uuid,
  status text not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  renewal_period text not null,
  auto_renew boolean not null default false,
  next_renewal_at timestamptz
);
create table public.business_plan_subscriptions(
  id uuid primary key,
  business_id uuid not null,
  plan_id uuid not null,
  status text not null,
  starts_at timestamptz not null,
  ends_at timestamptz
);

alter table public.business_credit_wallets enable row level security;
alter table public.credit_transactions enable row level security;
alter table public.platform_members enable row level security;
alter table public.platform_service_orders enable row level security;
alter table public.service_requests enable row level security;
alter table public.platform_service_subscriptions enable row level security;
alter table public.business_plan_subscriptions enable row level security;

grant all on public.business_credit_wallets,public.credit_transactions,public.platform_members,
  public.platform_service_orders,public.service_requests,public.platform_service_subscriptions,
  public.business_plan_subscriptions to anon,authenticated,service_role;

create policy wallet_read on public.business_credit_wallets for select to authenticated using(true);
create policy credit_transactions_read on public.credit_transactions for select to authenticated using(true);
create policy platform_members_read_own on public.platform_members for select to authenticated using(user_id=(select auth.uid()));
create policy platform_service_orders_read on public.platform_service_orders for select to authenticated using(requester_user_id=(select auth.uid()));
create policy service_requests_requester_insert on public.service_requests for insert to authenticated with check(requester_user_id=(select auth.uid()));
create policy service_requests_requester_read on public.service_requests for select to authenticated using(requester_user_id=(select auth.uid()));
create policy "service requests requester update" on public.service_requests for update to authenticated using(requester_user_id=(select auth.uid())) with check(requester_user_id=(select auth.uid()));
create policy service_requests_admin_update on public.service_requests for update to authenticated using(exists(select 1 from public.platform_members pm where pm.user_id=(select auth.uid()) and pm.active and pm.role='super_admin')) with check(exists(select 1 from public.platform_members pm where pm.user_id=(select auth.uid()) and pm.active and pm.role='super_admin'));
create policy platform_service_subscriptions_read on public.platform_service_subscriptions for select to authenticated using(true);
create policy platform_service_subscriptions_owner_update on public.platform_service_subscriptions for update to authenticated using(true) with check(true);
create policy business_plan_subscriptions_read on public.business_plan_subscriptions for select to authenticated using(true);

insert into public.business_credit_wallets(id,business_id,credits_balance)
values('60000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001',100);
insert into public.platform_members(user_id,active,role)
values('00000000-0000-4000-8000-000000000004',true,'super_admin');
insert into public.platform_service_subscriptions(id,service_id,business_id,status,starts_at,ends_at,renewal_period)
values('70000000-0000-4000-8000-000000000001','80000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001','PENDING',now(),now()+interval '30 days','MONTHLY');

create or replace function public.test_admin_adjust_wallet(p_wallet_id uuid,p_delta integer)
returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $$
begin
  if not exists(select 1 from public.platform_members pm where pm.user_id=auth.uid() and pm.active and pm.role='super_admin') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  update public.business_credit_wallets set credits_balance=credits_balance+p_delta where id=p_wallet_id;
  insert into public.credit_transactions(wallet_id,delta_credits,reason) values(p_wallet_id,p_delta,'CI adjustment');
end;
$$;
create or replace function public.test_admin_update_service_request(p_request_id uuid,p_status text)
returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $$
begin
  if not exists(select 1 from public.platform_members pm where pm.user_id=auth.uid() and pm.active and pm.role='super_admin') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  update public.service_requests set status=p_status where id=p_request_id;
end;
$$;
create or replace function public.test_admin_activate_platform_subscription(p_subscription_id uuid)
returns void language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $$
begin
  if not exists(select 1 from public.platform_members pm where pm.user_id=auth.uid() and pm.active and pm.role='super_admin') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  update public.platform_service_subscriptions set status='ACTIVE'
  where id=p_subscription_id;
end;
$$;
revoke all on function public.test_admin_adjust_wallet(uuid,integer) from public,anon,authenticated;
revoke all on function public.test_admin_update_service_request(uuid,text) from public,anon,authenticated;
revoke all on function public.test_admin_activate_platform_subscription(uuid) from public,anon,authenticated;
grant execute on function public.test_admin_adjust_wallet(uuid,integer) to authenticated;
grant execute on function public.test_admin_update_service_request(uuid,text) to authenticated;
grant execute on function public.test_admin_activate_platform_subscription(uuid) to authenticated;
