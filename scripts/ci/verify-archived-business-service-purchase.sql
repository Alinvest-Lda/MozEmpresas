-- Verify archived memberships are denied for both purchase methods while active
-- business memberships remain eligible. Run as authenticated with a JWT subject.
grant execute on function public.create_mpesa_platform_service_order(uuid,uuid,uuid,uuid) to authenticated;
grant execute on function public.purchase_platform_service_with_credits(uuid,uuid,uuid,uuid) to authenticated;
set role authenticated;
do $verify$
declare
  v_actor uuid := '10000000-0000-4000-8000-000000000001';
  v_archived_business uuid := '20000000-0000-4000-8000-000000000001';
  v_active_business uuid := '20000000-0000-4000-8000-000000000002';
  v_service uuid := '30000000-0000-4000-8000-000000000001';
  v_mpesa_key uuid := '40000000-0000-4000-8000-000000000001';
  v_credit_key uuid := '40000000-0000-4000-8000-000000000002';
  v_result jsonb;
  v_order uuid;
  v_balance integer;
begin
  perform set_config('request.jwt.claim.sub',v_actor::text,true);

  insert into public.businesses(id,owner_id,archived_at) values
    (v_archived_business,'10000000-0000-4000-8000-000000000099',now()),
    (v_active_business,'10000000-0000-4000-8000-000000000099',null);
  insert into public.business_members(business_id,user_id,role) values
    (v_archived_business,v_actor,'admin'),
    (v_active_business,v_actor,'admin');
  insert into public.platform_services(id,name,active,price,currency,renewal_period,billing,default_term_days)
  values(v_service,'E2E service',true,100,'MZN',null,null,30);
  insert into public.business_credit_wallets(business_id,balance_credits,updated_at)
  values(v_active_business,500,now());

  begin
    perform public.create_mpesa_platform_service_order(v_service,v_archived_business,v_actor,v_mpesa_key);
    raise exception 'Archived business unexpectedly created an M-Pesa order';
  exception when others then
    if sqlerrm <> 'FORBIDDEN' then raise; end if;
  end;

  begin
    perform public.purchase_platform_service_with_credits(v_service,v_archived_business,v_actor,v_credit_key);
    raise exception 'Archived business unexpectedly purchased with credits';
  exception when others then
    if sqlerrm <> 'FORBIDDEN' then raise; end if;
  end;

  v_result := public.create_mpesa_platform_service_order(v_service,v_active_business,v_actor,v_mpesa_key);
  if coalesce((v_result->>'already_exists')::boolean,true) then
    raise exception 'Active business member could not create a fresh M-Pesa order';
  end if;

  v_order := public.purchase_platform_service_with_credits(v_service,v_active_business,v_actor,v_credit_key);
  if v_order is null then raise exception 'Active business member credit purchase returned no order'; end if;

  select balance_credits into v_balance
  from public.business_credit_wallets where business_id=v_active_business;
  if v_balance <> 400 then raise exception 'Credit wallet balance mismatch: %',v_balance; end if;

  if (select count(*) from public.platform_service_orders where business_id=v_active_business) <> 2 then
    raise exception 'Expected both active-business orders to be recorded';
  end if;
end
$verify$;
reset role;
