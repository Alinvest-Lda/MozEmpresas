-- Isolated fixture for platform staff governance migrations F3.56/F3.57.
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;
create schema if not exists auth;
grant usage on schema auth to authenticated;
create table auth.users(id uuid primary key,email text not null);
create table auth.sessions(id uuid primary key,user_id uuid not null references auth.users(id));
create schema if not exists private;
do $service_role$
begin
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end
$service_role$;
create table public.profiles(id uuid primary key references auth.users(id),full_name text,account_status text not null);
alter table public.profiles add column user_type text not null default 'empresa';
create table public.partner_accounts(id uuid primary key,name text not null,updated_at timestamptz not null default now());
alter table public.partner_accounts
  add column legal_name text,
  add column tax_id text,
  add column billing_address text,
  add column billing_city text,
  add column contact_email text,
  add column contact_phone text,
  add column operating_model text not null default 'MANAGED',
  add column status text not null default 'ACTIVE',
  add column description text,
  add column internal_notes text;
create table public.partner_contacts(
 id uuid primary key default gen_random_uuid(),account_id uuid not null references public.partner_accounts(id),
 full_name text not null,role_title text,email text,phone text,is_primary boolean not null default false,
 is_billing_contact boolean not null default false,receives_reports boolean not null default true,
 active boolean not null default true,updated_at timestamptz not null default now()
);
create table public.partner_contracts(id uuid primary key default gen_random_uuid(),account_id uuid not null references public.partner_accounts(id),status text not null default 'DRAFT',contract_code text,title text,contract_type text,starts_on date,ends_on date,contracted_amount_mzn numeric,currency text,billing_frequency text,payment_terms text,signed_document_path text,updated_at timestamptz not null default now(),renewal_status text not null default 'NOT_REVIEWED',renewal_due_on date,renewal_owner_user_id uuid,renewal_notes text);
create table public.partner_service_engagements(id uuid primary key default gen_random_uuid(),account_id uuid not null references public.partner_accounts(id),status text not null default 'RECEIVED',assigned_commercial_user_id uuid,assigned_operations_user_id uuid,due_at timestamptz,received_at timestamptz not null default now());
create table public.partner_report_deliveries(id uuid primary key default gen_random_uuid(),account_id uuid not null references public.partner_accounts(id),status text not null default 'DRAFT',storage_path text,external_url text,delivery_reference text);
create table public.financial_documents(id uuid primary key default gen_random_uuid(),partner_account_id uuid,business_id uuid,user_id uuid,issued_by_internal_user_id uuid,contract_id uuid,engagement_id uuid,campaign_id uuid,document_type text,document_number text,status text,amount_mzn numeric,currency text,reference_type text,reference_id uuid);
create table public.financial_payments(id uuid primary key default gen_random_uuid(),partner_account_id uuid,business_id uuid,user_id uuid,contract_id uuid,engagement_id uuid,campaign_id uuid,document_id uuid,amount_mzn numeric,currency text,method text,status text,reference text,bank_name text,payer_name text,transfer_date date,proof_url text,verified_by uuid,verified_at timestamptz,confirmed_at timestamptz,verification_notes text);

create table public.partner_ad_products(id uuid primary key default gen_random_uuid(),credit_price integer);
create table public.partner_ad_payment_orders(id uuid primary key default gen_random_uuid(),campaign_id uuid,status text not null,payment_method text,amount_mzn numeric,credits_charged integer,financial_document_id uuid,financial_payment_id uuid,provider_transaction_id text,payment_reference text,confirmed_at timestamptz,updated_at timestamptz default now());
alter table public.partner_ad_payment_orders enable row level security;
grant select on public.partner_ad_payment_orders to authenticated;
create policy "partner ad payment order superadmin read"
  on public.partner_ad_payment_orders for select to authenticated using (true);
insert into public.partner_ad_payment_orders(id,campaign_id,status)
values('61000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000001','PENDING');
create table public.partner_ad_campaigns(id uuid primary key default gen_random_uuid(),account_id uuid not null references public.partner_accounts(id));
create table public.partner_ad_targets(id uuid primary key default gen_random_uuid(),campaign_id uuid not null);
create table public.partner_ad_campaign_status_events(id uuid primary key default gen_random_uuid(),account_id uuid);
create table public.partner_ad_payment_adjustments(id uuid primary key default gen_random_uuid(),account_id uuid,order_id uuid,campaign_id uuid,adjustment_type text,amount_mzn numeric,credits integer,external_refund_reference text,reason text,actor_user_id uuid);
create table public.business_credit_wallets(id uuid primary key default gen_random_uuid(),business_id uuid,balance_credits integer,updated_at timestamptz default now());

create table public.partner_entitlements(id uuid primary key default gen_random_uuid(),account_id uuid not null references public.partner_accounts(id),entitlement_type text not null,status text not null default 'ACTIVE',scope text,starts_at timestamptz,ends_at timestamptz);
create table public.partner_documents(
 id uuid primary key default gen_random_uuid(),account_id uuid not null references public.partner_accounts(id),
 document_type text not null,parent_type text not null,parent_id uuid,series_key text not null default 'GENERAL',
 title text not null default 'Documento de teste',original_filename text not null default 'test.pdf',storage_path text not null,uploaded_by uuid,version_number integer not null default 1,previous_version_id uuid,mime_type text not null default 'application/pdf',size_bytes bigint not null default 128,sha256_hash text not null default repeat('a',64),notes text
);
alter table public.partner_contacts add column created_by uuid;
create schema if not exists storage;
grant usage on schema storage to authenticated;
create table storage.objects(bucket_id text not null,name text not null);
create policy "partner campaign proof upload" on storage.objects for insert to authenticated with check (true);
create policy "partner campaign proof read" on storage.objects for select to authenticated using (true);
create function public.can_upload_partner_payment_proof(text)
returns boolean language sql stable as $fn$ select true $fn$;
grant execute on function public.can_upload_partner_payment_proof(text) to authenticated;
create table public.partner_relationship_action_plans(id uuid primary key default gen_random_uuid(),account_id uuid not null references public.partner_accounts(id));
create table public.partner_relationship_action_history(id bigint generated always as identity primary key,action_id uuid not null,account_id uuid not null);
create table public.partner_relationship_audit(
 id uuid primary key default gen_random_uuid(),entity_type text not null,entity_id uuid not null,account_id uuid,
 actor_user_id uuid,action text not null,before_state jsonb,after_state jsonb,reason text,created_at timestamptz not null default now()
);
create table public.partner_operational_audit(
 id uuid primary key default gen_random_uuid(),account_id uuid not null,entity_type text not null,entity_id uuid not null,
 action text not null,actor_user_id uuid,before_state jsonb,after_state jsonb,reason text,created_at timestamptz not null default now()
);
create or replace function storage.foldername(text) returns text[] language sql immutable as $$
 select string_to_array($1,'/')
$$;

alter table public.partner_accounts enable row level security;
alter table public.partner_contacts enable row level security;
alter table public.partner_contracts enable row level security;
alter table public.partner_service_engagements enable row level security;
alter table public.partner_report_deliveries enable row level security;
alter table public.partner_entitlements enable row level security;
alter table public.partner_documents enable row level security;
alter table public.partner_relationship_audit enable row level security;
alter table public.partner_operational_audit enable row level security;
alter table public.partner_relationship_action_plans enable row level security;
alter table public.partner_relationship_action_history enable row level security;
create or replace function public.is_super_admin()
returns boolean language sql stable as $fn$ select false $fn$;
create or replace function public.current_partner_account_id()
returns uuid language sql stable as $fn$ select null::uuid $fn$;
create or replace function public.current_partner_opportunity_role()
returns text language sql stable as $fn$ select null::text $fn$;
create policy "partner accounts read own ad campaigns" on public.partner_ad_campaigns for select to authenticated using (account_id=public.current_partner_account_id() and public.current_partner_opportunity_role() is not null);
create policy "partner accounts read own ad targets" on public.partner_ad_targets for select to authenticated using (exists(select 1 from public.partner_ad_campaigns c where c.id=partner_ad_targets.campaign_id and c.account_id=public.current_partner_account_id()) and public.current_partner_opportunity_role() is not null);
create policy "partner accounts read own entitlements" on public.partner_entitlements for select to authenticated using (account_id=public.current_partner_account_id() and public.current_partner_opportunity_role() is not null);
create policy "partner members read own ad payment adjustments" on public.partner_ad_payment_adjustments for select to authenticated using ((account_id=public.current_partner_account_id() and public.current_partner_opportunity_role() is not null) or public.is_super_admin());
create policy partner_ad_campaign_status_events_read_scope on public.partner_ad_campaign_status_events for select to authenticated using (public.is_super_admin() or (account_id=public.current_partner_account_id() and public.current_partner_opportunity_role() is not null));
drop policy if exists "partner ad payment order superadmin read" on public.partner_ad_payment_orders;
create policy "partner ad payment order superadmin read" on public.partner_ad_payment_orders for select to authenticated using (public.is_super_admin());
alter table public.partner_ad_targets enable row level security;
alter table public.partner_ad_campaign_status_events enable row level security;
alter table public.partner_ad_payment_adjustments enable row level security;
grant select on public.partner_ad_targets,public.partner_ad_campaign_status_events,public.partner_ad_payment_adjustments to authenticated;
alter table public.partner_ad_campaigns enable row level security;
alter table storage.objects enable row level security;
alter table public.financial_documents enable row level security;
alter table public.financial_payments enable row level security;
grant select,insert,update,delete on public.partner_accounts to authenticated;
grant select,insert,update,delete on public.partner_contacts to authenticated;
grant select,insert,update,delete on public.partner_contracts to authenticated;
grant select,insert,update,delete on public.partner_service_engagements to authenticated;
grant select,insert,update,delete on public.partner_report_deliveries to authenticated;
grant select,insert,update on public.partner_entitlements to authenticated;
grant select,insert on public.partner_documents to authenticated;
grant select on public.partner_relationship_audit,public.partner_operational_audit to authenticated;
grant select,insert,update on public.partner_relationship_action_plans to authenticated;
grant select,insert on public.partner_relationship_action_history to authenticated;
grant select,insert on public.partner_ad_campaigns to authenticated;
grant select,insert on storage.objects to authenticated;
grant select,insert,update,delete on public.financial_documents to authenticated;
grant select,insert,update,delete on public.financial_payments to authenticated;
create table public.partner_account_members(account_id uuid not null references public.partner_accounts(id),user_id uuid not null references auth.users(id),active boolean not null,updated_at timestamptz not null default now(),primary key(account_id,user_id));
create table private.partner_access_grants(id uuid primary key,email text not null,status text not null,account_id uuid);
create function public.partner_access_create(text,text,timestamptz,uuid) returns uuid language sql as $$ select gen_random_uuid() $$;
create function public.partner_access_validate(text) returns table(email text,expires_at timestamptz) language sql as $$ select null::text,null::timestamptz where false $$;
create function public.partner_access_claim(text,uuid) returns boolean language sql as $$ select false $$;
grant execute on function public.partner_access_create(text,text,timestamptz,uuid) to authenticated,service_role;
grant execute on function public.partner_access_validate(text) to anon,authenticated,service_role;
grant execute on function public.partner_access_claim(text,uuid) to authenticated,service_role;
create table public.platform_members(user_id uuid primary key references auth.users(id),role text not null,active boolean not null);
grant select on public.platform_members to authenticated;
create or replace function auth.uid() returns uuid language sql stable as $auth_uid$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$auth_uid$;

create or replace function public.is_super_admin()
returns boolean language sql stable security definer
set search_path=pg_catalog,public,auth,pg_temp
as $is_super_admin$
 select exists(
  select 1 from public.platform_members pm
  where pm.user_id=auth.uid() and pm.active=true and pm.role='super_admin'
 )
$is_super_admin$;
insert into auth.users values
 ('40000000-0000-4000-8000-000000000001','actor@example.test'),
 ('40000000-0000-4000-8000-000000000002','staff@example.test'),
 ('40000000-0000-4000-8000-000000000003','admin@example.test'),
 ('40000000-0000-4000-8000-000000000004','ordinary@example.test'),
 ('40000000-0000-4000-8000-000000000005','partner@example.test'),
 ('40000000-0000-4000-8000-000000000006','system-admin@example.test'),
 ('40000000-0000-4000-8000-000000000007','operations-manager@example.test'),
 ('40000000-0000-4000-8000-000000000008','content-manager@example.test'),
 ('40000000-0000-4000-8000-000000000009','commercial-manager@example.test'),
 ('40000000-0000-4000-8000-000000000010','intelligence-analyst@example.test');
insert into public.profiles values
 ('40000000-0000-4000-8000-000000000001','Actor Admin','ACTIVE'),
 ('40000000-0000-4000-8000-000000000002','Staff Member','ACTIVE'),
 ('40000000-0000-4000-8000-000000000003','Second Admin','ACTIVE'),
 ('40000000-0000-4000-8000-000000000004','Ordinary User','ACTIVE'),
 ('40000000-0000-4000-8000-000000000005','Partner User','ACTIVE'),
 ('40000000-0000-4000-8000-000000000006','System Admin','ACTIVE'),
 ('40000000-0000-4000-8000-000000000007','Operations Manager','ACTIVE'),
 ('40000000-0000-4000-8000-000000000008','Content Manager','ACTIVE'),
 ('40000000-0000-4000-8000-000000000009','Commercial Manager','ACTIVE'),
 ('40000000-0000-4000-8000-000000000010','Intelligence Analyst','ACTIVE');
insert into public.platform_members values
 ('40000000-0000-4000-8000-000000000001','super_admin',true),
 ('40000000-0000-4000-8000-000000000002','support',true),
 ('40000000-0000-4000-8000-000000000003','super_admin',true),
 ('40000000-0000-4000-8000-000000000006','system_admin',true),
 ('40000000-0000-4000-8000-000000000007','operations_manager',true),
 ('40000000-0000-4000-8000-000000000008','content_manager',true),
 ('40000000-0000-4000-8000-000000000009','commercial_manager',true),
 ('40000000-0000-4000-8000-000000000010','intelligence_analyst',true);
insert into auth.sessions values
 ('50000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000002');

update public.profiles set user_type='parceiro' where id='40000000-0000-4000-8000-000000000005';
insert into public.partner_accounts(id,name,operating_model) values ('60000000-0000-4000-8000-000000000001','Parceiro de Teste','SELF_SERVICE');
insert into public.partner_account_members values ('60000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000005',true,now());
insert into private.partner_access_grants values ('70000000-0000-4000-8000-000000000001','pending@example.test','PENDING','60000000-0000-4000-8000-000000000001');
insert into auth.sessions values ('50000000-0000-4000-8000-000000000002','40000000-0000-4000-8000-000000000005');
