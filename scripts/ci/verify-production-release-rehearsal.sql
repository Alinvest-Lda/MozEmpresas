-- Behaviour of the forward advertising migration on the rehearsed release.
\set ON_ERROR_STOP on
begin;
insert into auth.users(id,email) values('a0000000-0000-4000-8000-000000000001','admin@example.test'),('a0000000-0000-4000-8000-000000000002','owner@example.test');
insert into public.profiles(id,full_name) values('a0000000-0000-4000-8000-000000000001','Admin'),('a0000000-0000-4000-8000-000000000002','Owner') on conflict(id) do nothing;
insert into public.platform_members(user_id,role,active) values('a0000000-0000-4000-8000-000000000001','super_admin',true);
insert into public.businesses(id,owner_id,name,slug) values('b0000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-000000000002','Empresa','empresa-ensaio');
do $t$
declare v_product uuid; v_paid uuid; v_credit uuid; v jsonb; v_starts timestamptz:=now()+interval '3 days';
begin
  insert into public.ad_products(code,name,placement,slot,access_type,active,duration_days,direct_price_mzn,credit_price,capacity)
  values('ENSAIO','Ensaio','DIRECTORY','FEATURED','PAID',true,7,700,10,1) returning id into v_product;
  begin
    insert into public.ad_products(code,name,placement,slot,access_type,active,duration_days,direct_price_mzn,credit_price,capacity)
    values('ENSAIO_MAU','Ensaio','HOME','INFEED','PAID',true,7,700,10,1);
    raise exception 'TEST: undeliverable product accepted';
  exception when check_violation then null; end;

  -- A paused campaign keeps its place and can be cancelled only with refund evidence.
  insert into public.business_promotions(business_id,title,placement,slot,status,starts_at,ends_at,budget,currency,ad_product_id,payment_method,price_mzn,payment_reference,paid_at)
  values('b0000000-0000-4000-8000-000000000001','Paga','DIRECTORY','FEATURED','PAUSED',v_starts,v_starts+interval '7 days',700,'MZN',v_product,'MPESA',700,'PAGO123',now()) returning id into v_paid;
  insert into public.business_credit_wallets(business_id,balance_credits) values('b0000000-0000-4000-8000-000000000001',50)
    on conflict(business_id) do update set balance_credits=50;
  perform set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000002',true);
  begin
    perform public.purchase_promotion_with_credits('b0000000-0000-4000-8000-000000000001',v_product,null,'Outra',v_starts,'{}','{}');
    raise exception 'TEST: capacity of a paused campaign was resold';
  exception when others then if sqlerrm<>'NO_AVAILABILITY' then raise; end if; end;
  begin
    perform public.admin_cancel_business_promotion(v_paid,'Pedido da empresa',null);
    raise exception 'TEST: non-admin cancelled a campaign';
  exception when others then if sqlerrm<>'FORBIDDEN' then raise; end if; end;

  perform set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
  begin
    perform public.admin_cancel_business_promotion(v_paid,'Pedido da empresa',null);
    raise exception 'TEST: paid campaign cancelled without refund evidence';
  exception when others then if sqlerrm<>'MPESA_REFUND_REFERENCE_REQUIRED' then raise; end if; end;
  v:=public.admin_cancel_business_promotion(v_paid,'Pedido da empresa','ESTORNO123');
  if v->>'refund_type'<>'MPESA_REFUND' or (public.admin_cancel_business_promotion(v_paid,'Pedido da empresa','ESTORNO123')->>'already_processed')::boolean is not true then
    raise exception 'TEST: cancellation result %',v;
  end if;

  -- The freed place can be bought with credits; a future campaign waits and refunds in full.
  perform set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000002',true);
  v_credit:=(public.purchase_promotion_with_credits('b0000000-0000-4000-8000-000000000001',v_product,null,'Outra',v_starts,'{}','{}')->>'promotion_id')::uuid;
  if not exists(select 1 from public.business_promotions where id=v_credit and status='PENDING' and slot='FEATURED') then raise exception 'TEST: future campaign started early or has no slot'; end if;
  perform set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
  perform public.admin_cancel_business_promotion(v_credit,'Pedido da empresa',null);
  if (select balance_credits from public.business_credit_wallets where business_id='b0000000-0000-4000-8000-000000000001')<>50 then raise exception 'TEST: credits not refunded'; end if;
  raise notice 'PRODUCTION_RELEASE_REHEARSAL_OK';
end $t$;
rollback;
