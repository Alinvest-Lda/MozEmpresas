create extension if not exists pgcrypto;
create schema if not exists auth;
create schema if not exists private;
create schema if not exists storage;
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create or replace function auth.role() returns text language sql stable as $$
  select coalesce(current_setting('request.jwt.claim.role',true),'')
$$;

create table public.businesses(id uuid primary key,archived_at timestamptz);
create table storage.objects(
 id uuid primary key default gen_random_uuid(),
 bucket_id text not null,
 name text not null,
 unique(bucket_id,name)
);
create table public.credit_purchase_requests(
 id uuid primary key,business_id uuid not null,package_id uuid,amount_mzn numeric(14,2) not null,
 credits integer not null,status text not null,payment_method text,payment_reference text,
 provider_transaction_id text,payment_confirmed_at timestamptz,proof_path text,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create unique index credit_purchase_requests_payment_reference_uidx on public.credit_purchase_requests(payment_reference) where payment_reference is not null;
create unique index credit_purchase_requests_provider_transaction_uidx on public.credit_purchase_requests(provider_transaction_id) where provider_transaction_id is not null;
create table public.business_credit_wallets(
 id uuid primary key default gen_random_uuid(),business_id uuid not null unique,
 balance_credits integer not null default 0,updated_at timestamptz not null default now()
);
create table public.credit_transactions(
 id uuid primary key default gen_random_uuid(),wallet_id uuid not null,package_id uuid,type text not null,
 credits integer not null,amount_mzn numeric(14,2),reference_type text,reference_id uuid,description text,
 created_at timestamptz not null default now()
);
create table public.credit_payment_events(
 id uuid primary key default gen_random_uuid(),provider text not null,provider_transaction_id text not null,
 payment_reference text not null,request_id uuid not null,amount_mzn numeric(14,2) not null,
 currency text not null,event_type text not null,payload jsonb not null default '{}'::jsonb,
 processed_at timestamptz not null default now(),created_at timestamptz not null default now(),
 constraint credit_payment_events_provider_tx_unique unique(provider,provider_transaction_id)
);
create table public.platform_members(user_id uuid not null,active boolean not null,role text not null);
create table public.credit_purchase_decision_events(
 id uuid primary key default gen_random_uuid(),request_id uuid not null,actor_user_id uuid not null,
 previous_status text not null,new_status text not null,notes text,created_at timestamptz not null default now()
);
create table private.mpesa_gateway_callback_events(
 id uuid primary key default gen_random_uuid(),provider_transaction_id text not null,
 third_party_reference text not null,original_conversation_id text,result_code text,
 result_description text,processing_status text,delivery_count integer,first_received_at timestamptz,
 last_received_at timestamptz,reconciled_at timestamptz
);

create or replace function public.confirm_mpesa_credit_purchase(
 p_payment_reference text,p_provider_transaction_id text,p_amount_mzn numeric,p_currency text,p_payload jsonb default '{}'::jsonb
) returns jsonb language plpgsql security definer set search_path=public,pg_temp
as $function$
declare v_request public.credit_purchase_requests%rowtype; v_wallet public.business_credit_wallets%rowtype;
begin
 if coalesce(auth.role(),'')<>'service_role' then raise exception 'SERVICE_ROLE_REQUIRED'; end if;
 select * into v_request from public.credit_purchase_requests where payment_reference=p_payment_reference for update;
 if not found then raise exception 'PAYMENT_REFERENCE_NOT_FOUND'; end if;
 if p_amount_mzn is distinct from v_request.amount_mzn or upper(p_currency)<>'MZN' then raise exception 'PAYMENT_AMOUNT_MISMATCH'; end if;
 if v_request.status='PAID' and v_request.provider_transaction_id=p_provider_transaction_id then
   return jsonb_build_object('ok',true,'already_processed',true,'request_id',v_request.id);
 end if;
 if v_request.status not in ('REQUESTED','PAYMENT_PENDING') then raise exception 'PURCHASE_NOT_PAYABLE'; end if;
 insert into public.credit_payment_events(provider,provider_transaction_id,payment_reference,request_id,amount_mzn,currency,event_type,payload)
 values('MPESA',p_provider_transaction_id,p_payment_reference,v_request.id,p_amount_mzn,'MZN','PAYMENT_CONFIRMED',coalesce(p_payload,'{}'::jsonb))
 on conflict(provider,provider_transaction_id) do nothing;
 insert into public.business_credit_wallets(business_id,balance_credits) values(v_request.business_id,0)
 on conflict(business_id) do nothing;
 select * into v_wallet from public.business_credit_wallets where business_id=v_request.business_id for update;
 update public.business_credit_wallets set balance_credits=balance_credits+v_request.credits,updated_at=now() where id=v_wallet.id;
 insert into public.credit_transactions(wallet_id,package_id,type,credits,amount_mzn,reference_type,reference_id,description)
 values(v_wallet.id,v_request.package_id,'PURCHASE',v_request.credits,v_request.amount_mzn,'CREDIT_PURCHASE_REQUEST',v_request.id,'M-Pesa test settlement');
 update public.credit_purchase_requests set status='PAID',payment_method='MPESA',provider_transaction_id=p_provider_transaction_id,payment_confirmed_at=now(),updated_at=now() where id=v_request.id;
 return jsonb_build_object('ok',true,'already_processed',false,'request_id',v_request.id,'credits_added',v_request.credits);
end
$function$;

insert into public.businesses(id) values
 ('10000000-0000-4000-8000-000000000001'),
 ('10000000-0000-4000-8000-000000000002'),
 ('10000000-0000-4000-8000-000000000003'),
 ('10000000-0000-4000-8000-000000000004'),
 ('10000000-0000-4000-8000-000000000005'),
 ('10000000-0000-4000-8000-000000000006'),
 ('10000000-0000-4000-8000-000000000007'),
 ('10000000-0000-4000-8000-000000000008'),
 ('10000000-0000-4000-8000-000000000009');
insert into public.credit_purchase_requests(id,business_id,package_id,amount_mzn,credits,status,payment_method,payment_reference)
values
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',500,100,'PAYMENT_PENDING','MPESA','CRD001'),
 ('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000002',500,100,'PAYMENT_PENDING','BANK_TRANSFER','CRD002'),
 ('20000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000003','30000000-0000-4000-8000-000000000003',500,100,'PAYMENT_PENDING','MPESA','CRD003'),
 ('20000000-0000-4000-8000-000000000004','10000000-0000-4000-8000-000000000004','30000000-0000-4000-8000-000000000004',500,100,'PAYMENT_PENDING','MPESA','CRD004'),
 ('20000000-0000-4000-8000-000000000005','10000000-0000-4000-8000-000000000005','30000000-0000-4000-8000-000000000005',500,100,'PAYMENT_PENDING','MPESA','CRD005'),
 ('20000000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000006','30000000-0000-4000-8000-000000000006',500,100,'PAYMENT_PENDING','BANK_TRANSFER','CRD006'),
 ('20000000-0000-4000-8000-000000000007','10000000-0000-4000-8000-000000000007','30000000-0000-4000-8000-000000000007',500,100,'PAYMENT_PENDING','BANK_TRANSFER','CRD007'),
 ('20000000-0000-4000-8000-000000000008','10000000-0000-4000-8000-000000000008','30000000-0000-4000-8000-000000000008',500,100,'PAYMENT_PENDING','CASH','CRD008'),
 ('20000000-0000-4000-8000-000000000009','10000000-0000-4000-8000-000000000009','30000000-0000-4000-8000-000000000009',500,100,'PAYMENT_PENDING','BANK_TRANSFER','CRD009');
update public.credit_purchase_requests set created_at=now()-interval '25 hours' where id='20000000-0000-4000-8000-000000000007';
