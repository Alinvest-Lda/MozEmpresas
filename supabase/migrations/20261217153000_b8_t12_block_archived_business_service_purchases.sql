-- B8-T12: archived businesses cannot initiate or receive platform service purchases.
-- Keep the ownership and membership paths aligned: an active role is not sufficient
-- when the business itself has been archived.

create or replace function public.create_mpesa_platform_service_order(
  p_service_id uuid,
  p_business_id uuid,
  p_user_id uuid,
  p_idempotency_key uuid
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_service public.platform_services%rowtype;
  v_order public.platform_service_orders%rowtype;
  v_payment public.financial_payments%rowtype;
  v_reference text;
begin
  if auth.uid() is null or auth.uid() is distinct from p_user_id then
    raise exception 'UNAUTHENTICATED';
  end if;
  if p_service_id is null or p_business_id is null or p_idempotency_key is null then
    raise exception 'INVALID_PURCHASE_REQUEST';
  end if;
  if not exists (
    select 1 from public.businesses b
    where b.id=p_business_id and b.archived_at is null and b.owner_id=p_user_id
  ) and not exists (
    select 1
    from public.business_members bm
    join public.businesses b on b.id=bm.business_id and b.archived_at is null
    where bm.business_id=p_business_id and bm.user_id=p_user_id
      and bm.role in ('owner','admin','operator')
  ) then
    raise exception 'FORBIDDEN';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_business_id::text || ':' || p_idempotency_key::text, 0));

  select * into v_order from public.platform_service_orders
  where business_id=p_business_id and mpesa_idempotency_key=p_idempotency_key;
  if found then
    select * into v_payment from public.financial_payments
    where reference='SERVICE:'||v_order.id::text and method='MPESA';
    if not found then raise exception 'PAYMENT_RECORD_MISSING'; end if;
    return jsonb_build_object('order_id',v_order.id,'payment_id',v_payment.id,'reference',v_payment.reference,'already_exists',true);
  end if;

  select * into v_service from public.platform_services
  where id=p_service_id and active=true for share;
  if not found then raise exception 'SERVICE_NOT_FOUND'; end if;
  if v_service.price is null or v_service.price <= 0 then raise exception 'SERVICE_NOT_PRICED'; end if;

  insert into public.platform_service_orders(
    service_id,business_id,requester_user_id,amount_mzn,currency,payment_method,
    credits_charged,status,mpesa_reference,starts_at,ends_at,renewal_period,
    auto_renew,renewal_status,mpesa_idempotency_key
  ) values (
    v_service.id,p_business_id,p_user_id,v_service.price,v_service.currency,'MPESA',
    0,'PENDING_PAYMENT',null,null,null,v_service.renewal_period,false,'NONE',p_idempotency_key
  ) returning * into v_order;

  v_reference := 'SERVICE:'||v_order.id::text;
  update public.platform_service_orders set mpesa_reference=v_reference where id=v_order.id;

  insert into public.financial_payments(
    business_id,user_id,amount_mzn,currency,method,status,reference
  ) values (
    p_business_id,p_user_id,v_service.price,v_service.currency,'MPESA','PENDING',v_reference
  ) returning * into v_payment;

  return jsonb_build_object('order_id',v_order.id,'payment_id',v_payment.id,'reference',v_reference,'already_exists',false);
end
$function$;

create or replace function public.purchase_platform_service_with_credits(
  p_service_id uuid,
  p_business_id uuid,
  p_user_id uuid,
  p_idempotency_key uuid default null
) returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_service public.platform_services%rowtype;
  v_wallet public.business_credit_wallets%rowtype;
  v_order_id uuid;
  v_subscription_id uuid;
  v_credits integer;
  v_starts_at timestamptz := now();
  v_ends_at timestamptz;
  v_renewal_period text;
  v_renewal_status text := 'NONE';
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then
    raise exception 'UNAUTHENTICATED';
  end if;
  if p_service_id is null or p_business_id is null or p_idempotency_key is null then
    raise exception 'INVALID_PURCHASE_REQUEST';
  end if;

  if not exists (
    select 1 from public.businesses
    where id=p_business_id and archived_at is null and owner_id=p_user_id
  ) and not exists (
    select 1
    from public.business_members bm
    join public.businesses b on b.id=bm.business_id and b.archived_at is null
    where bm.business_id=p_business_id and bm.user_id=p_user_id
      and bm.role in ('owner','admin','operator')
  ) then
    raise exception 'FORBIDDEN';
  end if;

  select * into v_wallet
  from public.business_credit_wallets
  where business_id=p_business_id
  for update;
  if not found then raise exception 'NO_WALLET'; end if;

  select id into v_order_id
  from public.platform_service_orders
  where business_id=p_business_id and idempotency_key=p_idempotency_key;
  if found then
    return v_order_id;
  end if;

  select * into v_service
  from public.platform_services
  where id=p_service_id and active=true
  for share;
  if not found then raise exception 'SERVICE_NOT_FOUND'; end if;
  if v_service.price is null or v_service.price <= 0 then
    raise exception 'SERVICE_NOT_PRICED';
  end if;

  v_credits := ceil(v_service.price)::integer;
  if v_wallet.balance_credits < v_credits then
    raise exception 'INSUFFICIENT_CREDITS';
  end if;

  v_renewal_period := case
    when v_service.billing='MONTHLY' then 'MONTHLY'
    when v_service.billing='ANNUAL' then 'ANNUAL'
    else null
  end;
  v_ends_at := case
    when v_service.billing='MONTHLY' then v_starts_at + interval '1 month'
    when v_service.billing='ANNUAL' then v_starts_at + interval '1 year'
    when v_service.default_term_days is not null
      then v_starts_at + make_interval(days => v_service.default_term_days)
    else null
  end;
  v_renewal_status := case when v_renewal_period is null then 'NONE' else 'ACTIVE' end;

  update public.business_credit_wallets
  set balance_credits=balance_credits-v_credits,updated_at=now()
  where id=v_wallet.id;

  insert into public.platform_service_orders(
    service_id,business_id,requester_user_id,amount_mzn,currency,payment_method,
    credits_charged,status,starts_at,ends_at,renewal_period,auto_renew,
    renewal_status,idempotency_key
  ) values (
    v_service.id,p_business_id,p_user_id,v_service.price,
    coalesce(v_service.currency,'MZN'),'CREDITS',v_credits,'PAID',
    v_starts_at,v_ends_at,v_renewal_period,false,v_renewal_status,
    p_idempotency_key
  ) returning id into v_order_id;

  if v_renewal_period is not null then
    insert into public.platform_service_subscriptions(
      service_id,business_id,current_order_id,status,starts_at,ends_at,
      renewal_period,auto_renew,next_renewal_at
    ) values (
      v_service.id,p_business_id,v_order_id,'ACTIVE',v_starts_at,v_ends_at,
      v_renewal_period,false,v_ends_at
    ) returning id into v_subscription_id;
  end if;

  insert into public.credit_transactions(
    wallet_id,type,credits,amount_mzn,reference_type,reference_id,description
  ) values (
    v_wallet.id,'CONSUMPTION',-v_credits,v_service.price,
    'PLATFORM_SERVICE_ORDER',v_order_id,'Compra de serviço: '||v_service.name
  );

  insert into public.financial_documents(
    business_id,user_id,document_type,document_number,status,amount_mzn,currency,
    reference_type,reference_id,due_at,metadata
  ) values (
    p_business_id,p_user_id,'INVOICE',
    'INV-'||to_char(now(),'YYYYMMDD')||'-'||substr(replace(v_order_id::text,'-',''),1,8),
    'PAID',v_service.price,coalesce(v_service.currency,'MZN'),
    'PLATFORM_SERVICE_ORDER',v_order_id,v_ends_at,
    jsonb_build_object('subscription_id',v_subscription_id,'renewal_period',v_renewal_period)
  );

  return v_order_id;
end
$function$;
