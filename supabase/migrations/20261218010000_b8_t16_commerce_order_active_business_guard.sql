-- B8-T16: SECURITY DEFINER order creation must enforce listing and business
-- availability itself; row-level visibility policies do not constrain this RPC.
-- Lock active seller/buyer business rows in a stable order to serialize against
-- concurrent archive operations without introducing cross-order lock inversion.

create or replace function public.create_commerce_order(
  p_listing_id uuid,
  p_buyer_business_id uuid default null,
  p_quantity numeric default 1,
  p_notes text default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_user uuid := auth.uid();
  v_listing public.listings%rowtype;
  v_order_id uuid;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_listing_id is null or p_quantity is null or p_quantity <= 0 then
    raise exception 'INVALID_ORDER';
  end if;

  select * into v_listing
  from public.listings l
  where l.id = p_listing_id and l.status = 'PUBLISHED'
  for share;

  if v_listing.id is null then raise exception 'LISTING_NOT_AVAILABLE'; end if;
  if v_listing.owner_id = v_user then raise exception 'OWN_LISTING'; end if;

  -- Acquire shared locks in UUID order so archive operations cannot race the
  -- active-business check and reciprocal buyer/seller orders do not invert locks.
  perform 1
  from public.businesses b
  where b.id in (v_listing.business_id, p_buyer_business_id)
    and b.archived_at is null
  order by b.id
  for share;

  if v_listing.business_id is not null and not exists (
    select 1 from public.businesses b
    where b.id = v_listing.business_id and b.archived_at is null
  ) then
    raise exception 'LISTING_NOT_AVAILABLE';
  end if;

  if p_buyer_business_id is not null and not exists (
    select 1 from public.businesses b
    where b.id = p_buyer_business_id
      and b.archived_at is null
      and (
        b.owner_id = v_user
        or exists (
          select 1 from public.business_members bm
          where bm.business_id = b.id
            and bm.user_id = v_user
            and bm.role in ('owner','admin','operator')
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

revoke all on function public.create_commerce_order(uuid,uuid,numeric,text) from public, anon;
grant execute on function public.create_commerce_order(uuid,uuid,numeric,text) to authenticated;
