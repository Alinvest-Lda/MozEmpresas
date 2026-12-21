-- Two-tenant E2E fixture for partner advertising campaign creation.
-- Mirrors the current production RPC contract; uses disposable PostgreSQL only.
create extension if not exists pgcrypto;
do $roles$
begin
 if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
 if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;
create schema if not exists auth;
create table auth.users(id uuid primary key,email text not null);
create or replace function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;
create table public.profiles(id uuid primary key,user_type text not null,account_status text not null);
create table public.partner_accounts(id uuid primary key,name text not null,status text not null,portal_enabled boolean not null,business_id uuid);
create table public.partner_account_members(account_id uuid not null,user_id uuid not null,role text not null,active boolean not null);
create table public.partner_ad_products(id uuid primary key,duration_days integer not null,capacity integer not null,credit_price integer,active boolean not null,price_mzn numeric,surface text,slot text);
create table public.partner_ad_campaigns(id uuid primary key default gen_random_uuid(),account_id uuid not null,product_id uuid not null,title text not null,objective text,starts_at timestamptz not null,ends_at timestamptz not null,price_mzn numeric,surface text,slot text,payment_method_preference text,status text not null default 'REQUESTED');
create table public.partner_ad_targets(id uuid primary key default gen_random_uuid(),campaign_id uuid not null,target_type text not null,target_value text not null,unique(campaign_id,target_type,target_value));
insert into auth.users values
 ('20000000-0000-4000-8000-000000000001','owner-a@example.test'),
 ('20000000-0000-4000-8000-000000000002','manager-b@example.test'),
 ('20000000-0000-4000-8000-000000000003','viewer-c@example.test'),
 ('20000000-0000-4000-8000-000000000004','no-partner@example.test');
insert into public.profiles values
 ('20000000-0000-4000-8000-000000000001','parceiro','ACTIVE'),
 ('20000000-0000-4000-8000-000000000002','parceiro','ACTIVE'),
 ('20000000-0000-4000-8000-000000000003','parceiro','ACTIVE'),
 ('20000000-0000-4000-8000-000000000004','utilizador','ACTIVE');
insert into public.partner_accounts values
 ('10000000-0000-4000-8000-000000000001','Conta A','ACTIVE',true,null),
 ('10000000-0000-4000-8000-000000000002','Conta B','ACTIVE',true,null),
 ('10000000-0000-4000-8000-000000000003','Conta C','ACTIVE',true,null);
insert into public.partner_account_members values
 ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','owner',true),
 ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','manager',true),
 ('10000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000003','viewer',true);
insert into public.partner_ad_products values
 ('50000000-0000-4000-8000-000000000001',7,10,null,true,1200,'homepage','hero');

create or replace function public.current_partner_account_id()
returns uuid language sql stable security definer set search_path=public,pg_temp as $$
 with eligible as (
  select m.account_id from public.partner_account_members m
  join public.partner_accounts a on a.id=m.account_id
  join public.profiles p on p.id=m.user_id
  where m.user_id=auth.uid() and auth.uid() is not null and m.active=true
    and a.status='ACTIVE' and a.portal_enabled=true
    and p.user_type='parceiro' and p.account_status='ACTIVE'
 )
 select (array_agg(account_id))[1] from eligible having count(*)=1
$$;
create or replace function public.current_partner_opportunity_role()
returns text language sql stable security definer set search_path=public,pg_temp as $$
 select m.role from public.partner_account_members m
 join public.partner_accounts a on a.id=m.account_id
 join public.profiles p on p.id=m.user_id
 where m.user_id=auth.uid()
   and m.account_id=(select public.current_partner_account_id())
   and m.active=true and a.status='ACTIVE'
   and p.user_type='parceiro' and coalesce(p.account_status,'ACTIVE')='ACTIVE'
 limit 1
$$;
create or replace function public.partner_ad_request(
 p_product_id uuid,p_title text,p_objective text,p_starts_at timestamptz,
 p_ends_at timestamptz,p_targets jsonb,p_payment_method text default 'MPESA'
) returns uuid language plpgsql security definer set search_path=public,pg_temp as $function$
declare
 v_account uuid:=public.current_partner_account_id();
 v_id uuid; v_duration integer; v_capacity integer; v_credit_price integer;
 v_existing integer; v_business uuid; v_balance integer;
 v_targets jsonb:=coalesce(p_targets,'[]'::jsonb);
 v_method text:=upper(coalesce(p_payment_method,'MPESA'));
begin
 if auth.uid() is null or v_account is null then raise exception 'PARTNER_ACCOUNT_REQUIRED'; end if;
 if public.current_partner_opportunity_role() not in ('owner','manager') then raise exception 'FORBIDDEN'; end if;
 if v_method not in ('MPESA','CREDITS') then raise exception 'INVALID_PAYMENT_METHOD'; end if;
 if nullif(trim(coalesce(p_title,'')),'') is null or length(trim(p_title))>160 then raise exception 'INVALID_CAMPAIGN_TITLE'; end if;
 if p_starts_at is null or p_ends_at is null or p_starts_at<now() or p_ends_at<=p_starts_at then raise exception 'INVALID_CAMPAIGN_DATES'; end if;
 if jsonb_typeof(v_targets)<>'array' or jsonb_array_length(v_targets)>20 then raise exception 'INVALID_CAMPAIGN_TARGETS'; end if;
 select duration_days,capacity,credit_price into v_duration,v_capacity,v_credit_price
 from public.partner_ad_products where id=p_product_id and active=true for update;
 if v_duration is null then raise exception 'AD_PRODUCT_NOT_FOUND'; end if;
 if extract(epoch from (p_ends_at-p_starts_at))/86400>v_duration then raise exception 'CAMPAIGN_EXCEEDS_PRODUCT_DURATION'; end if;
 if v_method='CREDITS' then
  select business_id into v_business from public.partner_accounts where id=v_account and status='ACTIVE';
  if v_business is null then raise exception 'PARTNER_CREDIT_WALLET_NOT_LINKED'; end if;
  if v_credit_price is null or v_credit_price<=0 then raise exception 'PARTNER_AD_CREDIT_PRICE_NOT_CONFIGURED'; end if;
  select balance_credits into v_balance from public.business_credit_wallets where business_id=v_business;
  if v_balance is null then raise exception 'PARTNER_CREDIT_WALLET_NOT_FOUND'; end if;
  if v_balance<v_credit_price then raise exception 'INSUFFICIENT_CREDITS'; end if;
 end if;
 select count(*) into v_existing from public.partner_ad_campaigns c
 where c.product_id=p_product_id and c.status in ('REQUESTED','PENDING','UNDER_REVIEW','ACTIVE','RUNNING','PUBLISHED')
   and c.starts_at<p_ends_at and c.ends_at>p_starts_at;
 if v_existing>=greatest(v_capacity,1) then raise exception 'AD_SPACE_UNAVAILABLE'; end if;
 insert into public.partner_ad_campaigns(account_id,product_id,title,objective,starts_at,ends_at,price_mzn,surface,slot,payment_method_preference)
 select v_account,id,trim(p_title),nullif(trim(p_objective),''),p_starts_at,p_ends_at,price_mzn,surface,slot,v_method
 from public.partner_ad_products where id=p_product_id and active=true returning id into v_id;
 if v_id is null then raise exception 'AD_PRODUCT_NOT_FOUND'; end if;
 insert into public.partner_ad_targets(campaign_id,target_type,target_value)
 select v_id,x->>'type',left(trim(x->>'value'),160)
 from jsonb_array_elements(v_targets) x
 where x->>'type' in ('SECTOR','PROVINCE','CITY','COMPANY_SIZE','INTENT','CATEGORY')
   and nullif(trim(x->>'value'),'') is not null on conflict do nothing;
 return v_id;
end
$function$;
revoke all on function public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb,text) from public,anon;
grant execute on function public.partner_ad_request(uuid,text,text,timestamptz,timestamptz,jsonb,text) to authenticated;
revoke all on function public.current_partner_account_id() from public,anon;
revoke all on function public.current_partner_opportunity_role() from public,anon;
