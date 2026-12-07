-- B8-T09: commerce orders must be created and mutated through the
-- validated transactional RPCs. RLS scopes rows, but does not constrain
-- columns; direct PostgREST writes could otherwise alter financial fields or
-- bypass the order state machine.
create or replace function public.guard_commerce_order_rpc_boundary_b8_t09()
returns trigger
language plpgsql
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_operation text := current_setting('mozempresas.commerce_order_write', true);
  v_actor uuid := auth.uid();
begin
  if tg_op = 'INSERT' then
    if v_operation is distinct from 'create'
       or v_actor is null
       or new.buyer_user_id is distinct from v_actor then
      raise exception 'COMMERCE_ORDER_CREATION_REQUIRES_VALIDATED_RPC' using errcode='42501';
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if v_actor is null then
      raise exception 'COMMERCE_ORDER_MUTATION_ACTOR_REQUIRED' using errcode='42501';
    end if;

    if v_operation = 'status' then
      if new.id is distinct from old.id
         or new.buyer_user_id is distinct from old.buyer_user_id
         or new.buyer_business_id is distinct from old.buyer_business_id
         or new.currency is distinct from old.currency
         or new.subtotal is distinct from old.subtotal
         or new.total is distinct from old.total
         or new.notes is distinct from old.notes
         or new.created_at is distinct from old.created_at
         or new.payment_status is distinct from old.payment_status
         or new.payment_reference is distinct from old.payment_reference
         or new.paid_at is distinct from old.paid_at
         or new.fulfillment_status is distinct from old.fulfillment_status
         or new.service_started_at is distinct from old.service_started_at
         or new.completed_at is distinct from old.completed_at
         or new.status is not distinct from old.status then
        raise exception 'INVALID_COMMERCE_ORDER_STATUS_MUTATION' using errcode='42501';
      end if;
      return new;
    end if;

    if v_operation = 'progress' then
      if new.id is distinct from old.id
         or new.buyer_user_id is distinct from old.buyer_user_id
         or new.buyer_business_id is distinct from old.buyer_business_id
         or new.status is distinct from old.status
         or new.currency is distinct from old.currency
         or new.subtotal is distinct from old.subtotal
         or new.total is distinct from old.total
         or new.notes is distinct from old.notes
         or new.created_at is distinct from old.created_at then
        raise exception 'INVALID_COMMERCE_ORDER_PROGRESS_MUTATION' using errcode='42501';
      end if;
      return new;
    end if;

    raise exception 'COMMERCE_ORDER_UPDATE_REQUIRES_VALIDATED_RPC' using errcode='42501';
  end if;

  raise exception 'COMMERCE_ORDER_OPERATION_NOT_ALLOWED' using errcode='42501';
end;
$function$;

revoke all on function public.guard_commerce_order_rpc_boundary_b8_t09() from public, anon, authenticated, service_role;
drop trigger if exists guard_commerce_order_rpc_boundary_b8_t09 on public.commerce_orders;
create trigger guard_commerce_order_rpc_boundary_b8_t09
before insert or update on public.commerce_orders
for each row execute function public.guard_commerce_order_rpc_boundary_b8_t09();

create or replace function public.create_commerce_order(
  p_listing_id uuid,
  p_buyer_business_id uuid default null,
  p_quantity numeric default 1,
  p_notes text default null
) returns uuid
language plpgsql
set search_path = public
as $function$
declare
  v_user uuid := auth.uid();
  v_listing public.listings%rowtype;
  v_order_id uuid;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_quantity <= 0 then raise exception 'INVALID_QUANTITY'; end if;

  select * into v_listing
  from public.listings
  where id = p_listing_id and status = 'PUBLISHED'
  for share;

  if v_listing.id is null then raise exception 'LISTING_NOT_AVAILABLE'; end if;
  if v_listing.owner_id = v_user then raise exception 'OWN_LISTING'; end if;

  if p_buyer_business_id is not null and not exists (
    select 1 from public.businesses b
    where b.id = p_buyer_business_id
      and b.archived_at is null
      and (
        b.owner_id = v_user
        or exists (
          select 1 from public.business_members bm
          where bm.business_id = b.id and bm.user_id = v_user and bm.role in ('owner','admin','operator')
        )
      )
  ) then
    raise exception 'BUYER_BUSINESS_FORBIDDEN';
  end if;

  perform set_config('mozempresas.commerce_order_write', 'create', true);
  insert into public.commerce_orders (
    buyer_user_id, buyer_business_id, status, currency, subtotal, total, notes
  ) values (
    v_user, p_buyer_business_id, 'INTERESTED', coalesce(v_listing.currency, 'MZN'),
    coalesce(v_listing.price, 0), coalesce(v_listing.price, 0) * p_quantity, p_notes
  ) returning id into v_order_id;

  insert into public.commerce_order_items (
    order_id, listing_id, seller_business_id, title, type, quantity, unit_price,
    currency, line_total, metadata
  ) values (
    v_order_id, v_listing.id, v_listing.business_id, v_listing.title, v_listing.type,
    p_quantity, v_listing.price, coalesce(v_listing.currency, 'MZN'),
    case when v_listing.price is null then 0 else v_listing.price * p_quantity end,
    jsonb_build_object('transaction_mode','OFFLINE','quantity_requested',p_quantity)
  );

  insert into public.commerce_order_events (
    order_id, actor_user_id, event_type, to_status, note, metadata
  ) values (
    v_order_id, v_user, 'ORDER_CREATED', 'INTERESTED',
    'Interesse comercial registado. A negociação e qualquer compra decorrem fora da plataforma.',
    jsonb_build_object('buyer_business_id', p_buyer_business_id, 'listing_id', p_listing_id)
  );

  return v_order_id;
end;
$function$;

create or replace function public.transition_commerce_order(
  p_order_id uuid,
  p_new_status text,
  p_note text default null
) returns jsonb
language plpgsql
set search_path = public, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_order public.commerce_orders%rowtype;
  v_is_buyer boolean;
  v_is_seller boolean;
  v_note text := nullif(left(trim(coalesce(p_note, '')), 1000), '');
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_order_id is null or p_new_status not in
    ('CONTACTED','NEGOTIATING','AGREED','COMPLETED','CANCELLED') then
    raise exception 'INVALID_TRANSITION';
  end if;

  select * into v_order
  from public.commerce_orders
  where id = p_order_id
  for update;

  if not found then raise exception 'ORDER_NOT_FOUND'; end if;

  v_is_buyer := v_order.buyer_user_id = v_actor;
  v_is_seller := exists (
    select 1
    from public.commerce_order_items oi
    join public.businesses b on b.id = oi.seller_business_id
    where oi.order_id = p_order_id
      and (
        b.owner_id = v_actor
        or exists (
          select 1 from public.business_members bm
          where bm.business_id = b.id
            and bm.user_id = v_actor
            and bm.role in ('owner','admin','operator')
        )
      )
  );

  if not v_is_buyer and not v_is_seller then raise exception 'ORDER_FORBIDDEN'; end if;
  if v_order.status = p_new_status then
    return jsonb_build_object('order_id', p_order_id, 'status', p_new_status, 'already_processed', true);
  end if;

  if p_new_status = 'CANCELLED' then
    if not (v_order.status in ('INTERESTED','CONTACTED','NEGOTIATING') and v_is_buyer)
       and not (v_order.status in ('INTERESTED','CONTACTED','NEGOTIATING','AGREED') and v_is_seller) then
      raise exception 'INVALID_TRANSITION';
    end if;
  elsif not v_is_seller
     or not (
       (v_order.status = 'INTERESTED' and p_new_status = 'CONTACTED')
       or (v_order.status = 'CONTACTED' and p_new_status = 'NEGOTIATING')
       or (v_order.status = 'NEGOTIATING' and p_new_status = 'AGREED')
       or (v_order.status = 'AGREED' and p_new_status = 'COMPLETED')
     ) then
    raise exception 'INVALID_TRANSITION';
  end if;

  perform set_config('mozempresas.commerce_order_write', 'status', true);
  update public.commerce_orders
  set status = p_new_status, updated_at = now()
  where id = p_order_id;

  insert into public.commerce_order_events (
    order_id, actor_user_id, event_type, from_status, to_status, note, metadata
  ) values (
    p_order_id, v_actor, 'STATUS_CHANGED', v_order.status, p_new_status,
    coalesce(v_note, case when p_new_status = 'CANCELLED'
      then 'Pedido comercial cancelado.' else 'Estado do pedido actualizado.' end),
    jsonb_build_object('actor_type', case when v_is_buyer then 'BUYER' else 'SELLER' end)
  );

  return jsonb_build_object(
    'order_id', p_order_id, 'from_status', v_order.status,
    'status', p_new_status, 'already_processed', false
  );
end;
$function$;

create or replace function public.update_commerce_order_progress(
  p_order_id uuid,
  p_payment_status text,
  p_fulfillment_status text,
  p_payment_reference text default null
) returns void
language plpgsql
set search_path = public
as $function$
declare
  v_user uuid := auth.uid();
  v_current public.commerce_orders%rowtype;
  v_now timestamptz := now();
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_payment_status not in ('NOT_REQUIRED','PENDING','PROOF_SUBMITTED','PAID','FAILED','REFUNDED')
     or p_fulfillment_status not in ('NOT_STARTED','IN_PROGRESS','DELIVERED','COMPLETED','CANCELLED') then
    raise exception 'INVALID_PROGRESS';
  end if;

  select * into v_current
  from public.commerce_orders
  where id = p_order_id
    and exists (
      select 1
      from public.commerce_order_items oi
      join public.businesses b on b.id = oi.seller_business_id
      where oi.order_id = p_order_id
        and (
          b.owner_id = v_user
          or exists (
            select 1 from public.business_members bm
            where bm.business_id = b.id and bm.user_id = v_user and bm.role in ('owner','admin','operator')
          )
        )
    )
  for update;

  if v_current.id is null then raise exception 'ORDER_FORBIDDEN'; end if;
  if p_payment_status = 'PAID' and v_current.status not in ('AGREED','COMPLETED') then raise exception 'PAYMENT_BEFORE_AGREEMENT'; end if;

  perform set_config('mozempresas.commerce_order_write', 'progress', true);
  update public.commerce_orders
  set payment_status = p_payment_status,
      payment_reference = p_payment_reference,
      paid_at = case when p_payment_status = 'PAID' then coalesce(paid_at, v_now) else paid_at end,
      fulfillment_status = p_fulfillment_status,
      service_started_at = case when p_fulfillment_status = 'IN_PROGRESS' then coalesce(service_started_at, v_now) else service_started_at end,
      completed_at = case when p_fulfillment_status = 'COMPLETED' then coalesce(completed_at, v_now) else completed_at end
  where id = p_order_id;

  if v_current.payment_status is distinct from p_payment_status then
    insert into public.commerce_order_events (
      order_id, actor_user_id, event_type, from_status, to_status, note, metadata
    ) values (
      p_order_id, v_user, 'PAYMENT_UPDATED', v_current.payment_status, p_payment_status,
      'Estado de pagamento actualizado pela empresa vendedora.',
      jsonb_build_object('reference', p_payment_reference)
    );
  end if;

  if v_current.fulfillment_status is distinct from p_fulfillment_status then
    insert into public.commerce_order_events (
      order_id, actor_user_id, event_type, from_status, to_status, note, metadata
    ) values (
      p_order_id, v_user, 'FULFILLMENT_UPDATED', v_current.fulfillment_status, p_fulfillment_status,
      'Estado de execução actualizado pela empresa vendedora.',
      '{}'::jsonb
    );
  end if;
end;
$function$;
