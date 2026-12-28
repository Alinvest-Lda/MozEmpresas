create schema if not exists auth;
create schema if not exists storage;
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create table public.partner_ad_payment_orders(
  id uuid primary key default gen_random_uuid(),
  account_id uuid,
  campaign_id uuid,
  payment_method text,
  status text,
  financial_payment_id uuid,
  amount_mzn numeric(14,2),
  provider_transaction_id text,
  payment_reference text,
  external_refund_reference text,
  proof_path text,
  proof_submitted_at timestamptz,
  proof_submitted_by uuid,
  proof_mime_type text,
  proof_size_bytes bigint,
  created_by uuid,
  updated_at timestamptz
);
create table public.financial_payments(
  id uuid primary key default gen_random_uuid(),
  status text,
  method text,
  partner_account_id uuid,
  amount_mzn numeric(14,2),
  reference text,
  provider_transaction_id text
);
create table public.business_credit_wallets(id uuid primary key default gen_random_uuid(),business_id uuid,balance_credits integer);
create table public.partner_ad_campaigns(id uuid primary key default gen_random_uuid(),status text,starts_at timestamptz,ends_at timestamptz);
create table public.partner_ad_payment_adjustments(id uuid primary key default gen_random_uuid(),order_id uuid,campaign_id uuid,account_id uuid,adjustment_type text,amount_mzn numeric(14,2),credits integer,external_refund_reference text);
create table storage.objects(bucket_id text,name text);

create or replace function public.admin_confirm_partner_bank_transfer(p_payment_id uuid,p_note text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,pg_temp
as $function$
declare
 v_order public.partner_ad_payment_orders%rowtype;
 v_payment public.financial_payments%rowtype;
begin
 if not found or v_order.payment_method<>'BANK_TRANSFER' or v_order.status<>'PENDING' or v_order.financial_payment_id is distinct from p_payment_id or v_order.amount_mzn<>v_payment.amount_mzn then raise exception 'CAMPAIGN_PAYMENT_ORDER_MISMATCH'; end if;
 return '{}'::jsonb;
end
$function$;

create or replace function public.admin_issue_partner_ad_payment(p_campaign_id uuid,p_payment_method text,p_price_mzn numeric default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,pg_temp
as $function$
declare
 v_actor uuid:=auth.uid();
 v_order public.partner_ad_payment_orders%rowtype;
begin
 update public.partner_ad_payment_orders set external_refund_reference=null,created_by=v_actor,updated_at=now() where id=p_campaign_id;
 return '{}'::jsonb;
end
$function$;

create or replace function public.admin_cancel_partner_ad_campaign(p_campaign_id uuid,p_reason text,p_external_refund_reference text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,pg_temp
as $function$
declare
 v_actor uuid:=auth.uid();
 v_campaign public.partner_ad_campaigns%rowtype;
 v_order public.partner_ad_payment_orders%rowtype;
 v_wallet public.business_credit_wallets%rowtype; v_adjustment uuid; v_reference text:=nullif(trim(coalesce(p_external_refund_reference,'')), '');\n v_existing_adjustment public.partner_ad_payment_adjustments%rowtype; v_paid_at timestamptz; v_activation_deadline timestamptz;
begin
 if v_reference in (v_order.provider_transaction_id,v_order.payment_reference) then raise exception 'INVALID_EXTERNAL_REFUND_REFERENCE'; end if;
 if not found or v_order.status<>'PAID' then raise exception 'CAMPAIGN_NOT_SETTLED'; end if;\n if exists(select 1 from public.partner_ad_payment_adjustments where campaign_id=p_campaign_id) then\n   raise exception 'CAMPAIGN_ALREADY_REFUNDED';\n end if;
 return '{}'::jsonb;
end
$function$;
grant execute on function public.admin_confirm_partner_bank_transfer(uuid,text) to authenticated;
grant execute on function public.admin_issue_partner_ad_payment(uuid,text,numeric) to authenticated;
grant execute on function public.admin_cancel_partner_ad_campaign(uuid,text,text) to authenticated;
