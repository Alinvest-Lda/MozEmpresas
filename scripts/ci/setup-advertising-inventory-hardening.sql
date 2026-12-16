create role anon;
create role authenticated;
create role service_role;

create table public.ad_products(
 id uuid primary key,placement text,slot text,active boolean not null,access_type text not null
);
create table public.partner_ad_products(
 id uuid primary key,code text,name text,description text,placement text,surface text,slot text,
 duration_days integer,price_mzn numeric,capacity integer,credit_price integer,active boolean not null
);

create or replace function public.purchase_promotion_with_credits(
 p_business_id uuid,p_ad_product_id uuid,p_listing_id uuid,p_title text,p_starts_at timestamptz
) returns uuid language plpgsql security definer set search_path=public,pg_temp
as $function$
declare v_product public.ad_products%rowtype;
begin
 select * into v_product from public.ad_products where id=p_ad_product_id and active=true;
 if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;
 return v_product.id;
end;
$function$;

create or replace function public.purchase_promotion_with_credits(
 p_business_id uuid,p_ad_product_id uuid,p_listing_id uuid,p_title text,p_starts_at timestamptz,
 p_locations text[],p_categories text[]
) returns uuid language plpgsql security definer set search_path=public,pg_temp
as $function$
declare v_product public.ad_products%rowtype;
begin
 select * into v_product from public.ad_products where id=p_ad_product_id and active=true;
 if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;
 return v_product.id;
end;
$function$;

create or replace function public.request_promotion_with_mpesa(
 p_business_id uuid,p_ad_product_id uuid,p_listing_id uuid,p_title text,p_starts_at timestamptz,
 p_locations text[],p_categories text[]
) returns uuid language plpgsql security definer set search_path=public,pg_temp
as $function$
declare v_product public.ad_products%rowtype;
begin
 select * into v_product from public.ad_products where id=p_ad_product_id and active=true;
 if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;
 return v_product.id;
end;
$function$;

create or replace function public.partner_ad_request(
 p_product_id uuid,p_title text,p_objective text,p_starts_at timestamptz,p_ends_at timestamptz,p_targets jsonb
) returns uuid language plpgsql security definer set search_path=public,pg_temp
as $function$
declare v_duration integer;v_capacity integer;
begin
 select duration_days,capacity into v_duration,v_capacity from public.partner_ad_products
 where id=p_product_id and active=true for update;
 if v_duration is null then raise exception 'AD_PRODUCT_NOT_FOUND'; end if;
 return p_product_id;
end;
$function$;

create or replace function public.partner_ad_request(
 p_product_id uuid,p_title text,p_objective text,p_starts_at timestamptz,p_ends_at timestamptz,p_targets jsonb,
 p_payment_method text default 'MPESA'
) returns uuid language plpgsql security definer set search_path=public,pg_temp
as $function$
declare v_duration integer;v_capacity integer;v_credit_price integer;
begin
 select duration_days,capacity,credit_price into v_duration,v_capacity,v_credit_price
 from public.partner_ad_products where id=p_product_id and active=true for update;
 if v_duration is null then raise exception 'AD_PRODUCT_NOT_FOUND'; end if;
 return p_product_id;
end;
$function$;

create or replace function public.partner_ad_products_list()
returns table(id uuid,code text,name text,description text,placement text,duration_days integer,
 price_mzn numeric,capacity integer,credit_price integer,credit_payment_available boolean)
language sql stable security definer set search_path=public,pg_temp
as $function$
 select p.id,p.code,p.name,p.description,p.placement,p.duration_days,p.price_mzn,p.capacity,p.credit_price,false
 from public.partner_ad_products p
 where p.active=true
 order by p.price_mzn nulls last,p.name;
$function$;
