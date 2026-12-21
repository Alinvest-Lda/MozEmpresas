-- Isolated, production-shaped two-tenant fixture for the six partner read RPCs.
-- Function bodies mirror the current production definitions; no production data is used.
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end
$roles$;

create schema if not exists auth;
create table auth.users(id uuid primary key, email text not null);
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid
$$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.profiles(
 id uuid primary key, full_name text, user_type text not null, account_status text not null
);
create table public.partner_accounts(
 id uuid primary key, name text not null, status text not null, portal_enabled boolean not null,
 partner_code text, description text, website text, contact_email text, contact_phone text,
 business_id uuid
);
create table public.partner_account_members(
 id uuid primary key, account_id uuid not null references public.partner_accounts(id),
 user_id uuid not null references public.profiles(id), role text not null,
 active boolean not null, created_at timestamptz not null default now()
);
create table public.partner_ad_products(
 id uuid primary key, code text not null, name text not null, description text,
 placement text, duration_days integer, price_mzn numeric, capacity integer,
 credit_price integer, active boolean not null
);
create table public.partner_ad_campaigns(
 id uuid primary key, account_id uuid not null references public.partner_accounts(id),
 product_id uuid not null references public.partner_ad_products(id),
 title text not null, status text not null, starts_at timestamptz, ends_at timestamptz,
 price_mzn numeric, created_at timestamptz not null default now()
);
create table public.ad_delivery_events(
 id uuid primary key, campaign_source text not null, campaign_id uuid not null,
 event_type text not null
);
create table public.partner_entitlements(
 id uuid primary key, account_id uuid not null references public.partner_accounts(id),
 entitlement_type text not null, name text not null, description text, scope text,
 starts_at timestamptz, ends_at timestamptz, status text not null,
 created_at timestamptz not null default now()
);
create table public.business_credit_wallets(business_id uuid primary key, balance_credits integer not null);
create table public.platform_members(user_id uuid primary key,active boolean not null,role text not null);
create table public.financial_documents(id uuid primary key,partner_account_id uuid not null);
create table public.financial_payments(id uuid primary key,partner_account_id uuid not null);
create table public.partner_ad_payment_orders(id uuid primary key,account_id uuid not null);
create table public.partner_ad_payment_adjustments(id uuid primary key,account_id uuid not null);
alter table public.financial_documents enable row level security;
alter table public.financial_payments enable row level security;
alter table public.partner_ad_payment_orders enable row level security;
alter table public.partner_ad_payment_adjustments enable row level security;
grant select on public.financial_documents,public.financial_payments,
 public.partner_ad_payment_orders,public.partner_ad_payment_adjustments to authenticated;
create or replace function public.is_super_admin()
returns boolean language sql stable security definer set search_path=public,pg_temp as $fn$
 select exists(select 1 from public.platform_members pm
  where pm.user_id=auth.uid() and pm.active=true and pm.role='super_admin')
$fn$;
grant execute on function public.is_super_admin() to authenticated;

insert into auth.users values
 ('20000000-0000-4000-8000-000000000001','a@example.test'),
 ('20000000-0000-4000-8000-000000000002','b@example.test'),
 ('20000000-0000-4000-8000-000000000003','c@example.test');
insert into public.profiles values
 ('20000000-0000-4000-8000-000000000001','Utilizador A','parceiro','ACTIVE'),
 ('20000000-0000-4000-8000-000000000002','Utilizador B','parceiro','ACTIVE'),
 ('20000000-0000-4000-8000-000000000003','Utilizador C','parceiro','ACTIVE');
insert into public.partner_accounts(
 id,name,status,portal_enabled,partner_code,description,website,contact_email,contact_phone,business_id
) values
 ('10000000-0000-4000-8000-000000000001','Parceiro A','ACTIVE',true,'PA','Conta de teste A','https://a.example.test','a@example.test','840000001','30000000-0000-4000-8000-000000000001'),
 ('10000000-0000-4000-8000-000000000002','Parceiro B','ACTIVE',true,'PB','Conta de teste B','https://b.example.test','b@example.test','840000002','30000000-0000-4000-8000-000000000002');
insert into public.partner_account_members(id,account_id,user_id,role,active) values
 ('40000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','owner',true),
 ('40000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','manager',true);
insert into public.partner_ad_products values
 ('50000000-0000-4000-8000-000000000001','TEST-PRODUCT','Produto partilhado','Produto de catálogo','homepage',7,1000,10,10,true);
insert into public.partner_ad_campaigns values
 ('60000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001','Campanha A','ACTIVE',now(),now()+interval '7 days',1000,now()),
 ('60000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','50000000-0000-4000-8000-000000000001','Campanha B','ACTIVE',now(),now()+interval '7 days',1000,now());
insert into public.ad_delivery_events values
 ('70000000-0000-4000-8000-000000000001','partner','60000000-0000-4000-8000-000000000001','IMPRESSION'),
 ('70000000-0000-4000-8000-000000000002','partner','60000000-0000-4000-8000-000000000001','CLICK'),
 ('70000000-0000-4000-8000-000000000003','partner','60000000-0000-4000-8000-000000000001','IMPRESSION'),
 ('70000000-0000-4000-8000-000000000004','partner','60000000-0000-4000-8000-000000000002','IMPRESSION'),
 ('70000000-0000-4000-8000-000000000005','partner','60000000-0000-4000-8000-000000000002','CLICK');
insert into public.partner_entitlements values
 ('80000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','EXCLUSIVE','Direito A','A','national',now(),now()+interval '30 days','ACTIVE',now()),
 ('80000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','EXCLUSIVE','Direito B','B','national',now(),now()+interval '30 days','ACTIVE',now());
insert into public.business_credit_wallets values
 ('30000000-0000-4000-8000-000000000001',25),
 ('30000000-0000-4000-8000-000000000002',0);
insert into public.financial_documents values
 ('90000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001'),
 ('90000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002');
insert into public.financial_payments values
 ('91000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001'),
 ('91000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002');
insert into public.partner_ad_payment_orders values
 ('92000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001'),
 ('92000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002');
insert into public.partner_ad_payment_adjustments values
 ('93000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001'),
 ('93000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002');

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
returns text language sql stable security definer set search_path=public,pg_temp as $fn$
 select m.role from public.partner_account_members m
 where m.user_id=auth.uid()
   and m.account_id=(select public.current_partner_account_id())
   and m.active=true
 limit 1
$fn$;

create or replace function public.partner_account_members_list()
returns table(member_id uuid,user_id uuid,full_name text,email text,member_role text,active boolean,created_at timestamptz)
language sql stable security definer set search_path=public,pg_temp as $$
 select m.id,m.user_id,p.full_name,u.email,m.role,m.active,m.created_at
 from public.partner_account_members m join public.profiles p on p.id=m.user_id
 join auth.users u on u.id=m.user_id
 where m.account_id=public.current_partner_account_id()
 order by m.role='owner' desc,m.created_at asc
$$;

create or replace function public.partner_account_profile()
returns table(account_id uuid,account_name text,account_status text,partner_code text,description text,website text,contact_email text,contact_phone text)
language sql stable security definer set search_path=public,pg_temp as $$
 select a.id,a.name,a.status,a.partner_code,a.description,a.website,a.contact_email,a.contact_phone
 from public.partner_accounts a where a.id=public.current_partner_account_id() limit 1
$$;

create or replace function public.partner_ad_campaign_metrics()
returns table(campaign_id uuid,impressions bigint,clicks bigint)
language sql stable security definer set search_path=public,pg_temp as $$
 select c.id,count(e.id) filter(where e.event_type='IMPRESSION')::bigint,
 count(e.id) filter(where e.event_type='CLICK')::bigint
 from public.partner_ad_campaigns c left join public.ad_delivery_events e
 on e.campaign_source='partner' and e.campaign_id=c.id
 where c.account_id=public.current_partner_account_id() group by c.id
$$;

create or replace function public.partner_ad_campaigns_list()
returns table(id uuid,product_name text,placement text,title text,status text,starts_at timestamptz,ends_at timestamptz,price_mzn numeric,created_at timestamptz)
language sql stable security definer set search_path=public,pg_temp as $$
 select c.id,p.name,p.placement,c.title,c.status,c.starts_at,c.ends_at,c.price_mzn,c.created_at
 from public.partner_ad_campaigns c join public.partner_ad_products p on p.id=c.product_id
 where c.account_id=public.current_partner_account_id() order by c.created_at desc
$$;

create or replace function public.partner_ad_products_list()
returns table(id uuid,code text,name text,description text,placement text,duration_days integer,price_mzn numeric,capacity integer,credit_price integer,credit_payment_available boolean)
language sql stable security definer set search_path=public,pg_temp as $$
 select p.id,p.code,p.name,p.description,p.placement,p.duration_days,p.price_mzn,p.capacity,p.credit_price,
 (p.credit_price is not null and p.credit_price>0 and exists(
  select 1 from public.partner_accounts pa join public.business_credit_wallets w on w.business_id=pa.business_id
  where pa.id=public.current_partner_account_id() and pa.business_id is not null
   and pa.status='ACTIVE' and w.balance_credits>=p.credit_price
 )) as credit_payment_available
 from public.partner_ad_products p where p.active=true order by p.price_mzn nulls last,p.name
$$;

create or replace function public.partner_entitlements_list()
returns table(id uuid,entitlement_type text,name text,description text,scope text,starts_at timestamptz,ends_at timestamptz,status text)
language sql stable security definer set search_path=public,pg_temp as $$
 select e.id,e.entitlement_type,e.name,e.description,e.scope,e.starts_at,e.ends_at,e.status
 from public.partner_entitlements e where e.account_id=public.current_partner_account_id()
 order by e.status,e.created_at desc
$$;

grant execute on function public.current_partner_account_id() to authenticated;
grant execute on function public.partner_account_members_list() to authenticated;
grant execute on function public.partner_account_profile() to authenticated;
grant execute on function public.partner_ad_campaign_metrics() to authenticated;
grant execute on function public.partner_ad_campaigns_list() to authenticated;
grant execute on function public.partner_ad_products_list() to authenticated;
grant execute on function public.partner_entitlements_list() to authenticated;
revoke all on function public.partner_account_members_list() from anon;
revoke all on function public.partner_account_profile() from anon;
revoke all on function public.partner_ad_campaign_metrics() from anon;
revoke all on function public.partner_ad_campaigns_list() from anon;
revoke all on function public.partner_ad_products_list() from anon;
revoke all on function public.partner_entitlements_list() from anon;

-- PostgreSQL grants EXECUTE to PUBLIC on newly created functions by default.
-- Match production's effective ACLs, not only its direct role grants.
revoke all on function public.current_partner_account_id() from public, anon;
revoke all on function public.partner_account_members_list() from public, anon;
revoke all on function public.partner_account_profile() from public, anon;
revoke all on function public.partner_ad_campaign_metrics() from public, anon;
revoke all on function public.partner_ad_campaigns_list() from public, anon;
revoke all on function public.partner_ad_products_list() from public, anon;
revoke all on function public.partner_entitlements_list() from public, anon;
