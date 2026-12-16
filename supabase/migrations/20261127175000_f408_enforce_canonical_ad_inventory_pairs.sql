-- F4.08: enforce canonical public advertising inventory across catalogue,
-- checkout RPCs and partner product discovery. This version matches the live
-- function signatures and retains the legacy overloads without leaving bypasses.

alter table public.ad_products
  drop constraint if exists ad_products_paid_surface_slot_pair_f408;
alter table public.ad_products
  add constraint ad_products_paid_surface_slot_pair_f408
  check (
    not active or access_type<>'PAID' or
    (placement is not null and slot is not null and (
      (placement='HOME' and slot in ('HERO','BILLBOARD','EXCLUSIVE')) or
      (placement='DIRECTORY' and slot in ('BILLBOARD','FEATURED','INFEED','CONTEXT')) or
      (placement='MARKETPLACE' and slot in ('BILLBOARD','FEATURED','EXCLUSIVE','INFEED')) or
      (placement='OPPORTUNITIES' and slot in ('BILLBOARD','FEATURED','INFEED'))
    ))
  ) not valid;

alter table public.partner_ad_products
  drop constraint if exists partner_ad_products_public_surface_slot_pair_f408;
alter table public.partner_ad_products
  add constraint partner_ad_products_public_surface_slot_pair_f408
  check (
    not active or surface='PARTNER_INTELLIGENCE' or
    (surface is not null and slot is not null and (
      (surface='HOME' and slot in ('HERO','BILLBOARD','EXCLUSIVE')) or
      (surface='DIRECTORY' and slot in ('BILLBOARD','FEATURED','INFEED','CONTEXT')) or
      (surface='MARKETPLACE' and slot in ('BILLBOARD','FEATURED','EXCLUSIVE','INFEED')) or
      (surface='OPPORTUNITIES' and slot in ('BILLBOARD','FEATURED','INFEED'))
    ))
  ) not valid;

do $migration$
declare
  v_signature text;
  v_definition text;
  v_old text;
  v_new text;
  v_signatures text[] := array[
    'public.purchase_promotion_with_credits(uuid,uuid,uuid,text,timestamptz)',
    'public.purchase_promotion_with_credits(uuid,uuid,uuid,text,timestamptz,text[],text[])',
    'public.request_promotion_with_mpesa(uuid,uuid,uuid,text,timestamptz,text[],text[])'
  ];
begin
  foreach v_signature in array v_signatures loop
    if to_regprocedure(v_signature) is null then
      raise exception 'F408_REQUIRED_CHECKOUT_RPC_MISSING: %',v_signature;
    end if;
    select pg_get_functiondef(v_signature::regprocedure) into v_definition;
    v_old:=$old$if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;$old$;
    v_new:=$new$if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;
  if v_product.placement is null or v_product.slot is null or not (
    (v_product.placement='HOME' and v_product.slot in ('HERO','BILLBOARD','EXCLUSIVE')) or
    (v_product.placement='DIRECTORY' and v_product.slot in ('BILLBOARD','FEATURED','INFEED','CONTEXT')) or
    (v_product.placement='MARKETPLACE' and v_product.slot in ('BILLBOARD','FEATURED','EXCLUSIVE','INFEED')) or
    (v_product.placement='OPPORTUNITIES' and v_product.slot in ('BILLBOARD','FEATURED','INFEED'))
  ) then raise exception 'PRODUCT_NOT_DELIVERABLE'; end if;$new$;
    if position(v_old in v_definition)=0 then
      raise exception 'F408_CHECKOUT_PRODUCT_GUARD_NOT_FOUND: %',v_signature;
    end if;
    v_definition:=replace(v_definition,v_old,v_new);
    if position('PRODUCT_NOT_DELIVERABLE' in v_definition)=0 then
      raise exception 'F408_CHECKOUT_REWRITE_INCOMPLETE: %',v_signature;
    end if;
    execute v_definition;
  end loop;
end
$migration$;

do $migration$
declare
  v_signature text;
  v_definition text;
  v_old text;
  v_new text;
  v_signatures text[] := array[
    'public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb)',
    'public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb,text)'
  ];
begin
  foreach v_signature in array v_signatures loop
    if to_regprocedure(v_signature) is null then
      raise exception 'F408_PARTNER_REQUEST_RPC_MISSING: %',v_signature;
    end if;
    select pg_get_functiondef(v_signature::regprocedure) into v_definition;
    v_old:=$old$if v_duration is null then raise exception 'AD_PRODUCT_NOT_FOUND'; end if;$old$;
    v_new:=$new$if v_duration is null then raise exception 'AD_PRODUCT_NOT_FOUND'; end if;
  if not exists (
    select 1 from public.partner_ad_products p where p.id=p_product_id and p.active=true
      and p.surface is not null and p.slot is not null and (
        (p.surface='HOME' and p.slot in ('HERO','BILLBOARD','EXCLUSIVE')) or
        (p.surface='DIRECTORY' and p.slot in ('BILLBOARD','FEATURED','INFEED','CONTEXT')) or
        (p.surface='MARKETPLACE' and p.slot in ('BILLBOARD','FEATURED','EXCLUSIVE','INFEED')) or
        (p.surface='OPPORTUNITIES' and p.slot in ('BILLBOARD','FEATURED','INFEED'))
      )
  ) then raise exception 'AD_PRODUCT_NOT_DELIVERABLE'; end if;$new$;
    if position(v_old in v_definition)=0 then
      raise exception 'F408_PARTNER_REQUEST_PRODUCT_GUARD_NOT_FOUND: %',v_signature;
    end if;
    v_definition:=replace(v_definition,v_old,v_new);
    if position('AD_PRODUCT_NOT_DELIVERABLE' in v_definition)=0 then
      raise exception 'F408_PARTNER_REQUEST_REWRITE_INCOMPLETE: %',v_signature;
    end if;
    execute v_definition;
  end loop;

  select pg_get_functiondef('public.partner_ad_products_list()'::regprocedure) into v_definition;
  v_old:=$old$where p.active=true$old$;
  v_new:=$new$where p.active=true and p.surface is not null and p.slot is not null and (
    (p.surface='HOME' and p.slot in ('HERO','BILLBOARD','EXCLUSIVE')) or
    (p.surface='DIRECTORY' and p.slot in ('BILLBOARD','FEATURED','INFEED','CONTEXT')) or
    (p.surface='MARKETPLACE' and p.slot in ('BILLBOARD','FEATURED','EXCLUSIVE','INFEED')) or
    (p.surface='OPPORTUNITIES' and p.slot in ('BILLBOARD','FEATURED','INFEED'))
  )$new$;
  if position(v_old in v_definition)=0 then
    raise exception 'F408_PARTNER_CATALOGUE_ACTIVE_FILTER_NOT_FOUND';
  end if;
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;
end
$migration$;

alter function public.purchase_promotion_with_credits(uuid,uuid,uuid,text,timestamptz)
  set search_path=pg_catalog,public,pg_temp;
alter function public.purchase_promotion_with_credits(uuid,uuid,uuid,text,timestamptz,text[],text[])
  set search_path=pg_catalog,public,pg_temp;
alter function public.request_promotion_with_mpesa(uuid,uuid,uuid,text,timestamptz,text[],text[])
  set search_path=pg_catalog,public,pg_temp;
alter function public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb)
  set search_path=pg_catalog,public,pg_temp;
alter function public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb,text)
  set search_path=pg_catalog,public,pg_temp;
