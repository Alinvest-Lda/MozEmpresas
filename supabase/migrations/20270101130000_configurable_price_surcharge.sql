-- A percentage set by a Super Admin and added to every price paid in money:
-- services, credit packages and advertising. Purchases paid with credits keep the
-- catalogue price, because the percentage was already paid with the credits.
-- Agreed partner prices and sales between companies are not affected.
set lock_timeout = '10s';

alter table public.platform_billing_settings add column if not exists price_surcharge_percent numeric(5,2) not null default 0;
alter table public.platform_billing_settings drop constraint if exists platform_billing_settings_surcharge_check;
alter table public.platform_billing_settings add constraint platform_billing_settings_surcharge_check check (price_surcharge_percent between 0 and 30);

create or replace function public.current_price_surcharge() returns numeric
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select coalesce((select price_surcharge_percent from public.platform_billing_settings),0)
$$;
create or replace function public.price_with_surcharge(p_price numeric) returns numeric
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select round(p_price*(100+public.current_price_surcharge())/100,2)
$$;
revoke all on function public.current_price_surcharge() from public, anon;
revoke all on function public.price_with_surcharge(numeric) from public, anon;
grant execute on function public.current_price_surcharge() to authenticated, service_role;
grant execute on function public.price_with_surcharge(numeric) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_mpesa_platform_service_order(p_service_id uuid, p_business_id uuid, p_user_id uuid, p_idempotency_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
  -- Order, charge and document all use the final price.
  v_service.price := public.price_with_surcharge(v_service.price);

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

CREATE OR REPLACE FUNCTION public.request_promotion_with_mpesa(p_business_id uuid, p_ad_product_id uuid, p_listing_id uuid, p_title text, p_starts_at timestamp with time zone, p_locations text[] DEFAULT '{}'::text[], p_categories text[] DEFAULT '{}'::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_user uuid := auth.uid();
  v_product public.ad_products;
  v_end timestamptz;
  v_promotion uuid;
  v_factor numeric := 1;
  v_price numeric;
  v_locations text[] := coalesce(p_locations, '{}');
  v_categories text[] := coalesce(p_categories, '{}');
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = p_business_id and b.archived_at is null
  ) then raise exception 'BUSINESS_NOT_AVAILABLE'; end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = p_business_id
      and b.archived_at is null
      and b.owner_id = v_user
  ) and not exists (
    select 1 from public.business_members bm
    where bm.business_id = p_business_id
      and bm.user_id = v_user
      and bm.role in ('owner', 'admin', 'operator')
  ) then
    raise exception 'FORBIDDEN';
  end if;

  if p_starts_at is null or p_starts_at < now() then
    raise exception 'INVALID_CAMPAIGN_DATES';
  end if;
  if length(trim(coalesce(p_title, ''))) > 160 then
    raise exception 'INVALID_CAMPAIGN_TITLE';
  end if;
  if cardinality(v_locations) > 10 or cardinality(v_categories) > 10
     or exists (select 1 from unnest(v_locations || v_categories) x where length(trim(x)) = 0 or length(trim(x)) > 120) then
    raise exception 'INVALID_CAMPAIGN_TARGETS';
  end if;

  -- FOR UPDATE serializes paid and credit-backed reservations for this product.
  select * into v_product
  from public.ad_products
  where id = p_ad_product_id and active = true and access_type = 'PAID'
  for update;
  if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;
  if v_product.placement is null or v_product.slot is null or not (
      (v_product.placement='HOME' and v_product.slot in ('HERO','BILLBOARD','EXCLUSIVE')) or
      (v_product.placement='DIRECTORY' and v_product.slot in ('BILLBOARD','FEATURED','INFEED','CONTEXT')) or
      (v_product.placement='MARKETPLACE' and v_product.slot in ('BILLBOARD','FEATURED','EXCLUSIVE','INFEED')) or
      (v_product.placement='OPPORTUNITIES' and v_product.slot in ('BILLBOARD','FEATURED','INFEED'))
    ) then raise exception 'PRODUCT_NOT_DELIVERABLE'; end if;
  if v_product.direct_price_mzn is null or v_product.direct_price_mzn<=0 then
    raise exception 'INVALID_PRODUCT_PRICE';
  end if;

  if p_listing_id is not null and not exists (
    select 1 from public.listings l
    where l.id = p_listing_id and l.business_id = p_business_id and l.status = 'PUBLISHED'
  ) then
    raise exception 'LISTING_NOT_AVAILABLE';
  end if;

  if cardinality(v_locations) > 0 then v_factor := v_factor + 0.10; end if;
  if cardinality(v_categories) > 0 then v_factor := v_factor + 0.10; end if;
  v_price := public.price_with_surcharge(round(v_product.direct_price_mzn * v_factor, 2));
  v_end := p_starts_at + make_interval(days => v_product.duration_days);

  if (
    select count(*) from public.business_promotions bp
    where bp.ad_product_id = v_product.id
      and bp.status in ('PENDING', 'ACTIVE', 'PAUSED')
      and bp.starts_at < v_end and bp.ends_at > p_starts_at
  ) >= v_product.capacity then
    raise exception 'NO_AVAILABILITY';
  end if;

  insert into public.business_promotions(
    business_id, listing_id, title, placement, slot, status, starts_at, ends_at,
    budget, currency, ad_product_id, payment_method, price_mzn, audience_mode
  ) values (
    p_business_id, p_listing_id, coalesce(nullif(trim(p_title), ''), v_product.name),
    v_product.placement, v_product.slot, 'PENDING', p_starts_at, v_end, v_price, 'MZN',
    v_product.id, 'MPESA', v_price,
    case when cardinality(v_locations) + cardinality(v_categories) > 0 then 'TARGETED' else 'GENERAL' end
  ) returning id into v_promotion;

  insert into public.business_promotion_targets(promotion_id, target_type, target_value)
  select v_promotion, 'LOCATION', trim(x) from unnest(v_locations) x;
  insert into public.business_promotion_targets(promotion_id, target_type, target_value)
  select v_promotion, 'CATEGORY', trim(x) from unnest(v_categories) x;

  return jsonb_build_object('promotion_id', v_promotion, 'price_mzn', v_price, 'ends_at', v_end);
end;
$function$;

drop policy if exists "credit purchase requester create validated" on public.credit_purchase_requests;

create policy "credit purchase requester create validated"
on public.credit_purchase_requests
for insert
to authenticated
with check (
  requester_user_id = (select auth.uid())
  and payment_reference ~ '^ME[A-F0-9]{12}$'
  and provider_transaction_id is null
  and payment_confirmed_at is null
  and created_at = transaction_timestamp()
  and updated_at = transaction_timestamp()
  and length(coalesce(notes, '')) <= 2000
  and exists (
    select 1
    from public.credit_packages cp
    where cp.id = credit_purchase_requests.package_id
      and cp.active = true
      and public.price_with_surcharge(cp.price_mzn) = credit_purchase_requests.amount_mzn
      and cp.credit_volume = credit_purchase_requests.credits
  )
  and exists (
    select 1
    from public.businesses b
    where b.id = credit_purchase_requests.business_id
      and b.archived_at is null
      and (
        b.owner_id = (select auth.uid())
        or exists (
          select 1
          from public.business_members bm
          where bm.business_id = b.id
            and bm.user_id = (select auth.uid())
            and bm.role in ('owner', 'admin', 'operator')
        )
      )
  )
  and (
    (
      payment_method = 'MPESA'
      and status = 'PAYMENT_PENDING'
      and proof_path is null
    )
    or
    (
      payment_method = 'BANK_TRANSFER'
      and status = 'REQUESTED'
      and proof_path ~ (
        '^' || (select auth.uid())::text ||
        '/[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}[.](jpg|png|webp|pdf)$'
      )
      and exists (
        select 1
        from storage.objects so
        where so.bucket_id = 'payment-proofs'
          and so.name = credit_purchase_requests.proof_path
          and split_part(so.name, '/', 1) = (select auth.uid())::text
      )
    )
  )
);

revoke insert on public.credit_purchase_requests from public, anon;
grant insert on public.credit_purchase_requests to authenticated, service_role;
