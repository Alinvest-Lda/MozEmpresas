create extension if not exists pgcrypto;
create role anon;
create role authenticated;
create role service_role;

create table public.ad_products(id uuid primary key,placement text,slot text,active boolean,access_type text);
create table public.business_promotions(
 id uuid primary key default gen_random_uuid(),business_id uuid,title text,placement text,slot text,
 status text,starts_at timestamptz,ends_at timestamptz,price_mzn numeric,currency text,
 payment_method text,paid_at timestamptz,credits_charged integer
);
create table public.partner_ad_products(id uuid primary key,surface text,slot text,active boolean);
create table public.partner_ad_campaigns(id uuid primary key,surface text,slot text,status text);

create or replace function public.purchase_promotion_with_credits(
 p_business_id uuid,p_ad_product_id uuid,p_listing_id uuid,p_title text,p_starts_at timestamptz,
 p_locations text[],p_categories text[]
) returns uuid language plpgsql security definer set search_path=public,pg_temp
as $function$
declare v_product public.ad_products%rowtype;v_end timestamptz;v_price numeric:=500;v_id uuid;
begin
 select * into v_product from public.ad_products where id=p_ad_product_id and active=true;
 if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;
 v_end:=p_starts_at+interval '7 days';
 insert into public.business_promotions(placement,status,starts_at,ends_at,price_mzn,currency,slot)
 values(v_product.placement,'ACTIVE',p_starts_at,v_end,v_price,'MZN','HERO')
 returning id into v_id;
 return v_id;
end;
$function$;

create or replace function public.admin_update_advertising_status(
 p_entity_type text,p_entity_id uuid,p_new_status text,p_reason text,
 p_payment_method text,p_payment_reference text,p_paid_amount_mzn numeric
) returns void language plpgsql security definer set search_path=public,pg_temp
as $function$
declare v_old_status text;
begin
 select status::text into v_old_status from public.business_promotions where id=p_entity_id for update;
 if not found then raise exception 'ADVERTISING_ENTITY_NOT_FOUND' using errcode='P0002'; end if;
 if p_new_status='ACTIVE' and not exists(
      select 1 from public.business_promotions bp where bp.id=p_entity_id
        and bp.starts_at is not null and bp.ends_at is not null and bp.ends_at>now()
    ) then raise exception 'ADVERTISING_CAMPAIGN_WINDOW_CLOSED' using errcode='23514'; end if;
 update public.business_promotions set status=p_new_status where id=p_entity_id;
end;
$function$;

create or replace function public.admin_issue_partner_ad_payment(
 p_campaign_id uuid,p_payment_method text,p_price_mzn numeric default null
) returns jsonb language plpgsql security definer set search_path=public,pg_temp
as $function$
declare v_product public.partner_ad_products%rowtype;
begin
 select * into v_product from public.partner_ad_products where id=p_campaign_id and active=true;
 if not found then raise exception 'AD_PRODUCT_NOT_AVAILABLE'; end if;
 return jsonb_build_object('campaign_id',p_campaign_id);
end;
$function$;

create or replace function public.admin_transition_partner_ad_campaign(
 p_campaign_id uuid,p_new_status text
) returns jsonb language plpgsql security definer set search_path=public,pg_temp
as $function$
declare v_campaign public.partner_ad_campaigns%rowtype;
begin
 select * into v_campaign from public.partner_ad_campaigns where id=p_campaign_id for update;
 if not found then raise exception 'CAMPAIGN_NOT_FOUND' using errcode='P0002'; end if;
 update public.partner_ad_campaigns set status=p_new_status where id=p_campaign_id;
 return jsonb_build_object('campaign_id',p_campaign_id);
end;
$function$;
