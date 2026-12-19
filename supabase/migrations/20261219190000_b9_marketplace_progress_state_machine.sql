-- B9: make marketplace payment and fulfilment progress monotonic and auditable.
-- Marketplace remains a commercial-intent layer; payment and settlement occur outside the platform.

create or replace function public.transition_commerce_order(
  p_order_id uuid,
  p_new_status text,
  p_note text default null
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_order public.commerce_orders%rowtype;
  v_is_buyer boolean;
  v_is_seller boolean;
  v_note text := nullif(left(trim(coalesce(p_note,'')),1000),'');
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  if p_order_id is null or p_new_status not in ('CONTACTED','NEGOTIATING','AGREED','COMPLETED','CANCELLED') then
    raise exception 'INVALID_TRANSITION' using errcode='22023';
  end if;

  select * into v_order from public.commerce_orders where id=p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND' using errcode='P0002'; end if;

  v_is_buyer := v_order.buyer_user_id=v_actor;
  v_is_seller := exists(
    select 1 from public.commerce_order_items oi
    join public.businesses b on b.id=oi.seller_business_id
    where oi.order_id=p_order_id and (
      b.owner_id=v_actor or exists(
        select 1 from public.business_members bm
        where bm.business_id=b.id and bm.user_id=v_actor and bm.role in ('owner','admin','operator')
      )
    )
  );
  if not v_is_buyer and not v_is_seller then raise exception 'ORDER_FORBIDDEN' using errcode='42501'; end if;
  if v_order.status=p_new_status then
    return jsonb_build_object('order_id',p_order_id,'status',p_new_status,'already_processed',true);
  end if;

  if p_new_status='CANCELLED' then
    if v_is_buyer then
      if v_order.status not in ('INTERESTED','CONTACTED','NEGOTIATING') then raise exception 'INVALID_TRANSITION' using errcode='23514'; end if;
    elsif v_is_seller then
      if v_order.status not in ('INTERESTED','CONTACTED','NEGOTIATING','AGREED') then raise exception 'INVALID_TRANSITION' using errcode='23514'; end if;
      if v_order.payment_status='PAID' then raise exception 'ORDER_REFUND_REQUIRED_BEFORE_CANCELLATION' using errcode='23514'; end if;
      if v_order.fulfillment_status not in ('NOT_STARTED','CANCELLED') then raise exception 'ORDER_FULFILMENT_ALREADY_STARTED' using errcode='23514'; end if;
    else
      raise exception 'ORDER_FORBIDDEN' using errcode='42501';
    end if;
  elsif not v_is_seller or not (
    (v_order.status='INTERESTED' and p_new_status='CONTACTED') or
    (v_order.status='CONTACTED' and p_new_status='NEGOTIATING') or
    (v_order.status='NEGOTIATING' and p_new_status='AGREED') or
    (v_order.status='AGREED' and p_new_status='COMPLETED')
  ) then
    raise exception 'INVALID_TRANSITION' using errcode='23514';
  end if;

  perform set_config('mozempresas.commerce_order_write','status',true);
  update public.commerce_orders set status=p_new_status,updated_at=now() where id=p_order_id;

  insert into public.commerce_order_events(order_id,actor_user_id,event_type,from_status,to_status,note,metadata)
  values(p_order_id,v_actor,'STATUS_CHANGED',v_order.status,p_new_status,
    coalesce(v_note,case when p_new_status='CANCELLED' then 'Pedido comercial cancelado.' else 'Estado do pedido actualizado.' end),
    jsonb_build_object('actor_type',case when v_is_buyer then 'BUYER' else 'SELLER' end));

  return jsonb_build_object('order_id',p_order_id,'from_status',v_order.status,'status',p_new_status,'already_processed',false);
end;
$function$;

create or replace function public.update_commerce_order_progress(
  p_order_id uuid,
  p_payment_status text,
  p_fulfillment_status text,
  p_payment_reference text default null
) returns void
language plpgsql
security definer
set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare
  v_user uuid:=auth.uid();
  v_current public.commerce_orders%rowtype;
  v_reference text:=nullif(left(trim(coalesce(p_payment_reference,'')),200),'');
  v_now timestamptz:=now();
  v_payment_allowed boolean:=false;
  v_fulfillment_allowed boolean:=false;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  if p_order_id is null
    or p_payment_status not in ('NOT_REQUIRED','PENDING','PROOF_SUBMITTED','PAID','FAILED','REFUNDED')
    or p_fulfillment_status not in ('NOT_STARTED','IN_PROGRESS','DELIVERED','COMPLETED','CANCELLED')
    or length(coalesce(p_payment_reference,''))>200 then
    raise exception 'INVALID_PROGRESS' using errcode='22023';
  end if;

  select * into v_current
  from public.commerce_orders o
  where o.id=p_order_id
    and exists(
      select 1 from public.commerce_order_items oi
      join public.businesses b on b.id=oi.seller_business_id
      where oi.order_id=p_order_id and (
        b.owner_id=v_user or exists(
          select 1 from public.business_members bm
          where bm.business_id=b.id and bm.user_id=v_user and bm.role in ('owner','admin','operator')
        )
      )
    )
  for update;

  if v_current.id is null then raise exception 'ORDER_FORBIDDEN' using errcode='42501'; end if;

  v_payment_allowed :=
    p_payment_status=v_current.payment_status or
    (v_current.payment_status='NOT_REQUIRED' and p_payment_status in ('PENDING','PAID')) or
    (v_current.payment_status='PENDING' and p_payment_status in ('PROOF_SUBMITTED','PAID','FAILED','NOT_REQUIRED')) or
    (v_current.payment_status='PROOF_SUBMITTED' and p_payment_status in ('PENDING','PAID','FAILED')) or
    (v_current.payment_status='FAILED' and p_payment_status in ('PENDING','NOT_REQUIRED')) or
    (v_current.payment_status='PAID' and p_payment_status='REFUNDED');

  v_fulfillment_allowed :=
    p_fulfillment_status=v_current.fulfillment_status or
    (v_current.fulfillment_status='NOT_STARTED' and p_fulfillment_status in ('IN_PROGRESS','CANCELLED')) or
    (v_current.fulfillment_status='IN_PROGRESS' and p_fulfillment_status in ('DELIVERED','COMPLETED','CANCELLED')) or
    (v_current.fulfillment_status='DELIVERED' and p_fulfillment_status='COMPLETED');

  if not v_payment_allowed then raise exception 'INVALID_COMMERCE_PAYMENT_TRANSITION' using errcode='23514'; end if;
  if not v_fulfillment_allowed then raise exception 'INVALID_COMMERCE_FULFILLMENT_TRANSITION' using errcode='23514'; end if;

  if v_current.status='CANCELLED' then
    if v_current.payment_status<>'PAID' or p_payment_status<>'REFUNDED'
      or p_fulfillment_status is distinct from v_current.fulfillment_status then
      raise exception 'COMMERCE_ORDER_CANCELLED_PROGRESS_LOCKED' using errcode='23514';
    end if;
  elsif v_current.status not in ('AGREED','COMPLETED') then
    if p_payment_status is distinct from v_current.payment_status
      or p_fulfillment_status is distinct from v_current.fulfillment_status
      or v_reference is distinct from v_current.payment_reference then
      raise exception 'COMMERCE_ORDER_PROGRESS_REQUIRES_AGREEMENT' using errcode='23514';
    end if;
  end if;

  if p_payment_status='PAID' and v_current.status not in ('AGREED','COMPLETED') then
    raise exception 'PAYMENT_BEFORE_AGREEMENT' using errcode='23514';
  end if;

  if p_payment_status is not distinct from v_current.payment_status
    and v_reference is not distinct from v_current.payment_reference
    and p_fulfillment_status is not distinct from v_current.fulfillment_status then
    return;
  end if;

  perform set_config('mozempresas.commerce_order_write','progress',true);
  update public.commerce_orders
  set payment_status=p_payment_status,
      payment_reference=v_reference,
      paid_at=case when p_payment_status='PAID' then coalesce(paid_at,v_now) else paid_at end,
      fulfillment_status=p_fulfillment_status,
      service_started_at=case when p_fulfillment_status='IN_PROGRESS' then coalesce(service_started_at,v_now) else service_started_at end,
      completed_at=case when p_fulfillment_status='COMPLETED' then coalesce(completed_at,v_now) else completed_at end
  where id=p_order_id;

  if v_current.payment_status is distinct from p_payment_status
    or v_current.payment_reference is distinct from v_reference then
    insert into public.commerce_order_events(order_id,actor_user_id,event_type,from_status,to_status,note,metadata)
    values(p_order_id,v_user,'PAYMENT_UPDATED',v_current.payment_status,p_payment_status,
      case when v_current.payment_status is distinct from p_payment_status then 'Estado de pagamento actualizado pela empresa vendedora.'
        else 'Referência de pagamento actualizada pela empresa vendedora.' end,
      jsonb_build_object('reference',v_reference,'reference_changed',v_current.payment_reference is distinct from v_reference));
  end if;

  if v_current.fulfillment_status is distinct from p_fulfillment_status then
    insert into public.commerce_order_events(order_id,actor_user_id,event_type,from_status,to_status,note,metadata)
    values(p_order_id,v_user,'FULFILLMENT_UPDATED',v_current.fulfillment_status,p_fulfillment_status,
      'Estado de execução actualizado pela empresa vendedora.','{}'::jsonb);
  end if;
end;
$function$;

revoke all on function public.transition_commerce_order(uuid,text,text) from public,anon;
grant execute on function public.transition_commerce_order(uuid,text,text) to authenticated;
revoke all on function public.update_commerce_order_progress(uuid,text,text,text) from public,anon;
grant execute on function public.update_commerce_order_progress(uuid,text,text,text) to authenticated;
