\set ON_ERROR_STOP on

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);
insert into public.service_requests(id,requester_user_id) values('70000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000001');
do $requester$
begin
  if not has_table_privilege('authenticated','public.service_requests','INSERT')
     or not has_table_privilege('authenticated','public.service_requests','SELECT')
     or has_table_privilege('authenticated','public.service_requests','UPDATE')
     or has_table_privilege('authenticated','public.service_requests','DELETE') then
    raise exception 'ASSERTION_FAILED: service request direct write grants are not restricted';
  end if;
  if exists(select 1 from pg_policies where schemaname='public' and tablename='service_requests' and policyname='service requests requester update') then
    raise exception 'ASSERTION_FAILED: requester direct UPDATE policy remains';
  end if;
  begin
    update public.service_requests set status='ACCEPTED'
    where requester_user_id='00000000-0000-4000-8000-000000000001';
    raise exception 'ASSERTION_FAILED: requester directly changed service request state';
  exception when insufficient_privilege then null;
  end;
end
$requester$;
reset role;

-- The reasoned Super Admin RPC boundary remains capable of writing the ledger
-- and updating service request state through SECURITY DEFINER ownership.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000004',false);
select public.test_admin_adjust_wallet('60000000-0000-4000-8000-000000000001',25);
select public.test_admin_update_service_request(
  '70000000-0000-4000-8000-000000000002','QUOTED'
);
select public.test_admin_activate_platform_subscription('70000000-0000-4000-8000-000000000001');
reset role;

do $financial$
begin
  if exists(select 1 from pg_policies where schemaname='public' and tablename='platform_service_subscriptions' and policyname='service subscriptions owner update') then
    raise exception 'ASSERTION_FAILED: direct platform subscription UPDATE policy remains';
  end if;
  if has_table_privilege('authenticated','public.business_credit_wallets','INSERT')
     or has_table_privilege('authenticated','public.business_credit_wallets','UPDATE')
     or has_table_privilege('authenticated','public.business_credit_wallets','DELETE')
     or has_table_privilege('authenticated','public.credit_transactions','INSERT')
     or has_table_privilege('authenticated','public.credit_transactions','UPDATE')
     or has_table_privilege('authenticated','public.credit_transactions','DELETE')
     or has_table_privilege('authenticated','public.platform_members','INSERT')
     or has_table_privilege('authenticated','public.platform_members','UPDATE')
     or has_table_privilege('authenticated','public.platform_members','DELETE')
     or has_table_privilege('authenticated','public.platform_service_orders','INSERT')
     or has_table_privilege('authenticated','public.platform_service_orders','UPDATE')
     or has_table_privilege('authenticated','public.platform_service_orders','DELETE')
     or has_table_privilege('authenticated','public.platform_service_subscriptions','INSERT')
     or has_table_privilege('authenticated','public.platform_service_subscriptions','UPDATE')
     or has_table_privilege('authenticated','public.platform_service_subscriptions','DELETE')
     or has_table_privilege('authenticated','public.business_plan_subscriptions','INSERT')
     or has_table_privilege('authenticated','public.business_plan_subscriptions','UPDATE')
     or has_table_privilege('authenticated','public.business_plan_subscriptions','DELETE') then
    raise exception 'ASSERTION_FAILED: server-managed financial/platform tables retain direct DML';
  end if;
  if (select credits_balance from public.business_credit_wallets where id='60000000-0000-4000-8000-000000000001') <> 125 then
    raise exception 'ASSERTION_FAILED: privileged wallet adjustment did not persist';
  end if;
  if (select count(*) from public.credit_transactions) <> 1 then
    raise exception 'ASSERTION_FAILED: privileged credit transaction did not persist';
  end if;
  if (select status from public.service_requests limit 1) <> 'QUOTED' then
    raise exception 'ASSERTION_FAILED: privileged service request update did not persist';
  end if;
  if (select status from public.platform_service_subscriptions where id='70000000-0000-4000-8000-000000000001') <> 'ACTIVE' then
    raise exception 'ASSERTION_FAILED: privileged platform subscription update did not persist';
  end if;
end
$financial$;
