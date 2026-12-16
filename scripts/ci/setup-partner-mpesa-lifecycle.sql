-- Isolated fixture for F400/F403/F404/F411 partner M-Pesa lifecycle migrations.
create extension if not exists pgcrypto;

-- Roles normally supplied by Supabase, recreated for plain PostgreSQL CI.
do $roles$
begin
  create role anon nologin;
exception when duplicate_object then null;
end
$roles$;
do $roles$
begin
  create role authenticated nologin;
exception when duplicate_object then null;
end
$roles$;
do $roles$
begin
  create role service_role nologin bypassrls;
exception when duplicate_object then null;
end
$roles$;

create table public.financial_documents (
  id uuid primary key,
  status text not null
);
create table public.financial_payments (
  id uuid primary key,
  reference text not null unique,
  method text not null,
  partner_account_id uuid not null,
  status text not null,
  amount_mzn numeric not null,
  currency text not null,
  provider_transaction_id text,
  confirmed_at timestamptz,
  document_id uuid not null references public.financial_documents(id)
);
create table public.partner_ad_campaigns (
  id uuid primary key,
  account_id uuid not null,
  title text not null,
  starts_at timestamptz,
  ends_at timestamptz,
  status text not null,
  updated_at timestamptz not null default now()
);
create table public.partner_ad_payment_orders (
  id uuid primary key,
  account_id uuid not null,
  financial_payment_id uuid not null references public.financial_payments(id),
  campaign_id uuid not null references public.partner_ad_campaigns(id),
  amount_mzn numeric not null,
  status text not null,
  provider_transaction_id text,
  confirmed_at timestamptz,
  updated_at timestamptz not null default now()
);
create table public.notifications (
  id bigint generated always as identity primary key,
  user_id uuid,
  type text not null,
  title text not null,
  body text not null,
  resource_type text not null,
  resource_id uuid not null
);
create table public.partner_account_members (
  account_id uuid not null,
  user_id uuid not null,
  active boolean not null default true
);

create or replace function public.notify_business_and_partner_lifecycle_change()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $trigger$
begin
  if new.status is distinct from old.status then
    insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
    values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','BUSINESS_LIFECYCLE',
      case new.status when 'PAID' then 'Pagamento confirmado' else 'Operação não concluída' end,
      'Estado actualizado pelo trigger canónico.','PARTNER_AD_PAYMENT_ORDER',new.id);
  end if;
  return new;
end;
$trigger$;

create trigger partner_ad_payment_order_status_notification
after update of status on public.partner_ad_payment_orders
for each row execute function public.notify_business_and_partner_lifecycle_change();

create or replace function public.confirm_mpesa_partner_ad_payment(
  p_payment_reference text,p_provider_transaction_id text,p_amount_mzn numeric,p_currency text
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $function$
declare
  v_payment public.financial_payments%rowtype;
  v_order public.partner_ad_payment_orders%rowtype;
begin
  if p_payment_reference is null or p_provider_transaction_id is null
    or p_amount_mzn is null or p_currency<>'MZN' then
    raise exception 'INVALID_PARTNER_AD_PAYMENT';
  end if;
  select * into v_payment from public.financial_payments
  where reference=p_payment_reference and method='MPESA' and partner_account_id is not null
  for update;
  if not found then raise exception 'PARTNER_AD_PAYMENT_NOT_FOUND'; end if;
  select * into v_order from public.partner_ad_payment_orders
  where financial_payment_id=v_payment.id for update;
  if not found then raise exception 'PARTNER_AD_ORDER_NOT_FOUND'; end if;
  if v_payment.amount_mzn<>p_amount_mzn or v_payment.currency<>p_currency
    or v_order.amount_mzn<>p_amount_mzn then raise exception 'PAYMENT_AMOUNT_MISMATCH'; end if;
  if v_payment.status='CONFIRMED' and v_order.status='PAID' then
    if v_payment.provider_transaction_id=p_provider_transaction_id then
      return jsonb_build_object('order_id',v_order.id,'already_processed',true);
    end if;
    raise exception 'PARTNER_AD_PAYMENT_ALREADY_SETTLED';
  end if;
  if v_payment.status<>'PENDING' or v_order.status<>'PENDING' then
    raise exception 'PARTNER_AD_PAYMENT_NOT_PAYABLE';
  end if;
  update public.financial_payments set status='CONFIRMED',
    provider_transaction_id=p_provider_transaction_id,confirmed_at=now() where id=v_payment.id;
  update public.financial_documents set status='PAID' where id=v_payment.document_id;
  update public.partner_ad_payment_orders set status='PAID',
    provider_transaction_id=p_provider_transaction_id,confirmed_at=now(),updated_at=now()
    where id=v_order.id;
  update public.partner_ad_campaigns set status='ACTIVE',updated_at=now()
    where id=v_order.campaign_id and status='APPROVED';
  return jsonb_build_object('order_id',v_order.id,'campaign_id',v_order.campaign_id,'already_processed',false);
end;
$function$;

create or replace function public.fail_mpesa_partner_ad_payment(
  p_payment_reference text,p_provider_transaction_id text,p_amount_mzn numeric,p_currency text
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $function$
declare
  v_payment public.financial_payments%rowtype;
  v_order public.partner_ad_payment_orders%rowtype;
begin
  if p_payment_reference is null or p_provider_transaction_id is null
    or p_amount_mzn is null or p_currency<>'MZN' then
    raise exception 'INVALID_PARTNER_AD_PAYMENT';
  end if;
  select * into v_payment from public.financial_payments
  where reference=p_payment_reference and method='MPESA' and partner_account_id is not null for update;
  if not found then raise exception 'PARTNER_AD_PAYMENT_NOT_FOUND'; end if;
  select * into v_order from public.partner_ad_payment_orders
  where financial_payment_id=v_payment.id for update;
  if not found then raise exception 'PARTNER_AD_ORDER_NOT_FOUND'; end if;
  if v_payment.amount_mzn<>p_amount_mzn or v_order.amount_mzn<>p_amount_mzn then
    raise exception 'PAYMENT_AMOUNT_MISMATCH';
  end if;
  if v_payment.status='CONFIRMED' or v_order.status='PAID' then
    return jsonb_build_object('ignored',true,'reason','ALREADY_SETTLED','order_id',v_order.id);
  end if;
  if v_payment.status<>'PENDING' or v_order.status<>'PENDING' then
    return jsonb_build_object('ignored',true,'reason','NOT_PENDING','order_id',v_order.id);
  end if;
  update public.financial_payments set status='FAILED' where id=v_payment.id;
  update public.financial_documents set status='VOID' where id=v_payment.document_id;
  update public.partner_ad_payment_orders set status='FAILED',updated_at=now() where id=v_order.id;
  return jsonb_build_object('ignored',false,'order_id',v_order.id);
end;
$function$;

revoke all on function public.confirm_mpesa_partner_ad_payment(text,text,numeric,text) from public,anon,authenticated;
revoke all on function public.fail_mpesa_partner_ad_payment(text,text,numeric,text) from public,anon,authenticated;
grant execute on function public.confirm_mpesa_partner_ad_payment(text,text,numeric,text) to service_role;
grant execute on function public.fail_mpesa_partner_ad_payment(text,text,numeric,text) to service_role;
