-- Disposable, production-shaped two-tenant fixture for the six Partner read RPCs.
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end
$roles$;

create schema if not exists auth;
create table auth.users(id uuid primary key, email text);
create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;

create table public.profiles(
 id uuid primary key, full_name text not null, user_type text not null, account_status text not null
);
create table public.partner_accounts(
 id uuid primary key, name text not null, status text not null, portal_enabled boolean not null default true,
 partner_code text, description text, website text, contact_email text, contact_phone text, business_id uuid
);
create table public.partner_account_members(
 id uuid primary key, account_id uuid not null, user_id uuid not null, role text not null,
 active boolean not null, created_at timestamptz not null default now()
);
create table public.partner_ad_products(
 id uuid primary key, code text not null, name text not null, description text not null,
 placement text not null, duration_days integer not null, price_mzn numeric,
 capacity integer not null, credit_price integer, active boolean not null default true
);
create table public.partner_ad_campaigns(
 id uuid primary key, account_id uuid not null, product_id uuid not null, title text not null,
 status text not null, starts_at timestamptz, ends_at timestamptz, price_mzn numeric,
 created_at timestamptz not null default now()
);
create table public.ad_delivery_events(
 id uuid primary key, campaign_source text not null, campaign_id uuid not null,
 event_type text not null, visitor_key text not null, surface text not null, slot text not null,
 context jsonb not null default '{}'::jsonb, created_at timestamptz not null default now()
);
create table public.partner_entitlements(
 id uuid primary key, account_id uuid not null, entitlement_type text not null, name text not null,
 description text, scope text, starts_at timestamptz, ends_at timestamptz,
 status text not null, created_at timestamptz not null default now()
);
create table public.business_credit_wallets(
 id uuid primary key, business_id uuid not null, balance_credits integer not null,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

insert into public.profiles(id,full_name,user_type,account_status) values
 ('20000000-0000-4000-8000-000000000001','Membro A','parceiro','ACTIVE'),
 ('20000000-0000-4000-8000-000000000002','Membro B','parceiro','ACTIVE'),
 ('20000000-0000-4000-8000-000000000003','Utilizador sem organização','parceiro','ACTIVE');
insert into auth.users(id,email) values
 ('20000000-0000-4000-8000-000000000001','a@example.test'),
 ('20000000-0000-4000-8000-000000000002','b@example.test'),
 ('20000000-0000-4000-8000-000000000003','unassigned@example.test');

insert into public.partner_accounts(id,name,status,portal_enabled,partner_code,description,website,contact_email,contact_phone,business_id) values
 ('10000000-0000-4000-8000-000000000001','Organização A','ACTIVE',true,'ORG-A','Perfil A','https://a.example.test','a@org.test','258840000001','30000000-0000-4000-8000-000000000001'),
 ('10000000-0000-4000-8000-000000000002','Organização B','ACTIVE',true,'ORG-B','Perfil B','https://b.example.test','b@org.test','258840000002','30000000-0000-4000-8000-000000000002');
insert into public.partner_account_members(id,account_id,user_id,role,active) values
 ('40000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','owner',true),
 ('40000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','manager',true);

insert into public.partner_ad_products(id,code,name,description,placement,duration_days,price_mzn,capacity,credit_price,active) values
 ('50000000-0000-4000-8000-000000000001','P-TEST','Produto partilhado','Catálogo global','homepage',7,1000,10,10,true);
insert into public.partner_ad_campaigns(id,account_id,product_id,title,status,starts_at,ends_at,price_mzn) values
 ('60000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001','Campanha A','ACTIVE',now(),now()+interval '7 days',1000),
 ('60000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001','Campanha A 2','PAUSED',now(),now()+interval '7 days',1000),
 ('60000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000002','50000000-0000-4000-8000-000000000001','Campanha B','ACTIVE',now(),now()+interval '7 days',1000);
insert into public.ad_delivery_events(id,campaign_source,campaign_id,event_type,visitor_key,surface,slot) values
 ('70000000-0000-4000-8000-000000000001','partner','60000000-0000-4000-8000-000000000001','IMPRESSION','v-a','homepage','hero'),
 ('70000000-0000-4000-8000-000000000002','partner','60000000-0000-4000-8000-000000000001','CLICK','v-a','homepage','hero'),
 ('70000000-0000-4000-8000-000000000003','partner','60000000-0000-4000-8000-000000000003','IMPRESSION','v-b','homepage','hero');
insert into public.partner_entitlements(id,account_id,entitlement_type,name,description,scope,status) values
 ('80000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','FEATURE','Direito A','Só A','account','ACTIVE'),
 ('80000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','FEATURE','Direito B','Só B','account','ACTIVE');
insert into public.business_credit_wallets(id,business_id,balance_credits) values
 ('90000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',20),
 ('90000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000002',0);

create or replace function public.current_partner_account_id()
returns uuid language sql stable security definer set search_path=public,pg_temp
as $$
 with eligible as (
  select m.account_id from public.partner_account_members m
  join public.partner_accounts a on a.id=m.account_id
  join public.profiles p on p.id=m.user_id
  where m.user_id=auth.uid() and auth.uid() is not null and m.active=true
   and a.status='ACTIVE' and a.portal_enabled=true
   and p.user_type='parceiro' and p.account_status='ACTIVE'
 )
 select (array_agg(account_id))[1] from eligible having count(*)=1;
$$;
create or replace function public.current_partner_opportunity_role()
returns text language sql stable security definer set search_path=public,pg_temp
as $$
 select m.role from public.partner_account_members m
 join public.partner_accounts a on a.id=m.account_id
 join public.profiles p on p.id=m.user_id
 where m.user_id=auth.uid() and m.account_id=(select public.current_partner_account_id())
 and m.active=true and a.status='ACTIVE' and p.user_type='parceiro'
 and coalesce(p.account_status,'ACTIVE')='ACTIVE' limit 1;
$$;
create or replace function public.partner_account_members_list()
returns table(member_id uuid,user_id uuid,full_name text,email text,member_role text,active boolean,created_at timestamptz)
language sql stable security definer set search_path=public,pg_temp
as $$ select m.id,m.user_id,p.full_name,u.email,m.role,m.active,m.created_at
 from public.partner_account_members m join public.profiles p on p.id=m.user_id
 join auth.users u on u.id=m.user_id where m.account_id=public.current_partner_account_id()
 order by m.role='owner' desc,m.created_at asc $$;
create or replace function public.partner_account_profile()
returns table(account_id uuid,account_name text,account_status text,partner_code text,description text,website text,contact_email text,contact_phone text)
language sql stable security definer set search_path=public,pg_temp
as $$ select a.id,a.name,a.status,a.partner_code,a.description,a.website,a.contact_email,a.contact_phone
 from public.partner_accounts a where a.id=public.current_partner_account_id() limit 1 $$;
create or replace function public.partner_ad_campaign_metrics()
returns table(campaign_id uuid,impressions bigint,clicks bigint)
language sql stable security definer set search_path=public,pg_temp
as $$ select c.id,count(e.id) filter(where e.event_type='IMPRESSION')::bigint,
 count(e.id) filter(where e.event_type='CLICK')::bigint
 from public.partner_ad_campaigns c left join public.ad_delivery_events e
 on e.campaign_source='partner' and e.campaign_id=c.id
 where c.account_id=public.current_partner_account_id() group by c.id $$;
create or replace function public.partner_ad_campaigns_list()
returns table(id uuid,product_name text,placement text,title text,status text,starts_at timestamptz,ends_at timestamptz,price_mzn numeric,created_at timestamptz)
language sql stable security definer set search_path=public,pg_temp
as $$ select c.id,p.name,p.placement,c.title,c.status,c.starts_at,c.ends_at,c.price_mzn,c.created_at
 from public.partner_ad_campaigns c join public.partner_ad_products p on p.id=c.product_id
 where c.account_id=public.current_partner_account_id() order by c.created_at desc $$;
create or replace function public.partner_ad_products_list()
returns table(id uuid,code text,name text,description text,placement text,duration_days integer,price_mzn numeric,capacity integer,credit_price integer,credit_payment_available boolean)
language sql stable security definer set search_path=public,pg_temp
as $$ select p.id,p.code,p.name,p.description,p.placement,p.duration_days,p.price_mzn,p.capacity,p.credit_price,
 (p.credit_price is not null and p.credit_price>0 and exists(
  select 1 from public.partner_accounts pa join public.business_credit_wallets w on w.business_id=pa.business_id
  where pa.id=public.current_partner_account_id() and pa.business_id is not null
   and pa.status='ACTIVE' and w.balance_credits>=p.credit_price
 )) as credit_payment_available
 from public.partner_ad_products p where p.active=true order by p.price_mzn nulls last,p.name $$;
create or replace function public.partner_entitlements_list()
returns table(id uuid,entitlement_type text,name text,description text,scope text,starts_at timestamptz,ends_at timestamptz,status text)
language sql stable security definer set search_path=public,pg_temp
as $$ select e.id,e.entitlement_type,e.name,e.description,e.scope,e.starts_at,e.ends_at,e.status
 from public.partner_entitlements e where e.account_id=public.current_partner_account_id()
 order by e.status,e.created_at desc $$;

grant usage on schema public,auth to authenticated;
grant execute on function public.current_partner_account_id(),public.current_partner_opportunity_role(),
 public.partner_account_members_list(),public.partner_account_profile(),public.partner_ad_campaign_metrics(),
 public.partner_ad_campaigns_list(),public.partner_ad_products_list(),public.partner_entitlements_list() to authenticated;
