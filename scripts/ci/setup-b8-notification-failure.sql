do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end;$roles$;
create schema if not exists auth;
create extension if not exists pgcrypto;
create table auth.users(id uuid primary key);
create table public.platform_members(user_id uuid primary key references auth.users(id),active boolean not null,role text not null);
create or replace function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;
create or replace function public.is_super_admin() returns boolean language sql stable security definer
set search_path=pg_catalog,public,auth,pg_temp as $$
 select exists(select 1 from public.platform_members where user_id=auth.uid() and active and role='super_admin')
$$;
grant execute on function public.is_super_admin() to authenticated;
insert into auth.users(id) values
 ('00000000-0000-4000-8000-000000000001'),
 ('00000000-0000-4000-8000-000000000002');
insert into public.platform_members values
 ('00000000-0000-4000-8000-000000000001',true,'super_admin');

create or replace function public.fail_mpesa_partner_ad_payment(text,text,numeric,text)
returns void language plpgsql as $$
declare v_order record;
begin
 select '00000000-0000-4000-8000-000000000101'::uuid as campaign_id into v_order;
 begin
   raise exception 'simulate notification failure';
 exception when others then
   raise warning 'F404 notification failed for campaign %: %',v_order.campaign_id,sqlerrm;
 end;
end;$$;

create or replace function public.admin_confirm_business_promotion_mpesa_payment(uuid,text,numeric,text)
returns void language plpgsql as $$
declare v_promotion record;
begin
 select '00000000-0000-4000-8000-000000000102'::uuid as id into v_promotion;
 begin
   raise exception 'simulate notification failure';
 exception when others then
   raise warning 'F413 business payment notification failed for promotion %: %',v_promotion.id,sqlerrm;
 end;
end;$$;

create table public.business_promotions(id uuid primary key);
create table public.partner_ad_campaigns(id uuid primary key);

create or replace function public.capture_advertising_admin_status_event()
returns trigger language plpgsql as $$
begin
 begin
   raise exception 'simulate notification failure';
 exception when others then
   raise warning 'F414 business status notification failed for promotion %: %',new.id,sqlerrm;
 end;
 return new;
end;$$;
create trigger test_business_notification_failure after insert on public.business_promotions
for each row execute function public.capture_advertising_admin_status_event();

create or replace function public.record_partner_ad_campaign_status_event()
returns trigger language plpgsql as $$
begin
 begin
   raise exception 'simulate notification failure';
 exception when others then
   raise warning 'F414 partner status notification failed for campaign %: %',new.id,sqlerrm;
 end;
 return new;
end;$$;
create trigger test_partner_notification_failure after insert on public.partner_ad_campaigns
for each row execute function public.record_partner_ad_campaign_status_event();
