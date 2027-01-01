-- Forward delivery of advertising rules whose original files cannot be applied to
-- production: F3.82 and F3.97 (drop a signature and then revoke it), the capacity
-- and slot rules of F3.75, the partner activation of F3.91 and the canonical inventory pairs of F4.08 and F4.09.
-- Safe to run more than once.

-- 1. Cancellation of business campaigns, with refund evidence for paid ones.
alter table public.business_promotion_cancellations
  add column if not exists external_refund_reference text;
create unique index if not exists business_promotion_cancellations_external_refund_uidx
  on public.business_promotion_cancellations(external_refund_reference)
  where external_refund_reference is not null;

drop function if exists public.admin_cancel_business_promotion(uuid,text);

create or replace function public.admin_cancel_business_promotion(p_promotion_id uuid, p_reason text, p_external_refund_reference text default null)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public,pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_promotion public.business_promotions;
  v_wallet public.business_credit_wallets;
  v_refund integer := 0;
  v_external_reference text := nullif(trim(coalesce(p_external_refund_reference,'')), '');
  v_reason text := nullif(trim(coalesce(p_reason,'')),'');
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm where pm.user_id=v_actor and pm.active=true and pm.role='super_admin'
  ) then raise exception 'FORBIDDEN'; end if;
  if p_promotion_id is null or v_reason is null or length(v_reason)<8 or length(v_reason)>500 then
    raise exception 'INVALID_CANCELLATION';
  end if;
  select * into v_promotion from public.business_promotions where id=p_promotion_id for update;
  if not found then raise exception 'PROMOTION_NOT_FOUND'; end if;
  if v_promotion.status='CANCELLED' then
    return jsonb_build_object('promotion_id',p_promotion_id,'status','CANCELLED','already_processed',true,'credits_refunded',0);
  end if;
  if v_promotion.status not in ('PENDING','ACTIVE','PAUSED') or v_promotion.starts_at is null
    or (v_promotion.starts_at<=now() and not (v_promotion.status='PENDING' and v_promotion.ends_at<=now())) then
    raise exception 'CANCELLATION_NOT_ALLOWED';
  end if;
  if v_promotion.payment_method='CREDITS' then
    if v_external_reference is not null then raise exception 'UNEXPECTED_MPESA_REFUND_REFERENCE'; end if;
    v_refund := coalesce(v_promotion.credits_charged,0);
    if v_refund<=0 then raise exception 'CREDIT_REFUND_NOT_AVAILABLE'; end if;
    select * into v_wallet from public.business_credit_wallets where business_id=v_promotion.business_id for update;
    if not found then raise exception 'WALLET_NOT_FOUND'; end if;
    update public.business_credit_wallets set balance_credits=balance_credits+v_refund,updated_at=now() where id=v_wallet.id;
    insert into public.credit_transactions(wallet_id,type,credits,amount_mzn,reference_type,reference_id,description)
    values (v_wallet.id,'REFUND',v_refund,coalesce(v_promotion.price_mzn,0),'BUSINESS_PROMOTION_CANCEL',v_promotion.id,'Estorno de publicidade cancelada antes do início');
  elsif v_promotion.payment_method='MPESA' then
    if v_promotion.paid_at is not null then
      if v_external_reference is null or length(v_external_reference)<4 or length(v_external_reference)>160 then
        raise exception 'MPESA_REFUND_REFERENCE_REQUIRED';
      end if;
      if v_external_reference=v_promotion.payment_reference then raise exception 'INVALID_MPESA_REFUND_REFERENCE'; end if;
      if exists(select 1 from public.business_promotion_cancellations where external_refund_reference=v_external_reference) then
        raise exception 'MPESA_REFUND_REFERENCE_ALREADY_USED';
      end if;
    elsif v_external_reference is not null then
      raise exception 'UNEXPECTED_MPESA_REFUND_REFERENCE';
    end if;
  else
    raise exception 'PAYMENT_METHOD_NOT_SUPPORTED';
  end if;
  perform set_config('app.advertising_admin_reason',v_reason,true);
  update public.business_promotions set status='CANCELLED',updated_at=now() where id=v_promotion.id;
  insert into public.business_promotion_cancellations(promotion_id,business_id,payment_method,credits_refunded,reason,actor_user_id,external_refund_reference)
  values(v_promotion.id,v_promotion.business_id,coalesce(v_promotion.payment_method,'MPESA'),v_refund,v_reason,v_actor,v_external_reference);
  return jsonb_build_object(
    'promotion_id',v_promotion.id,'status','CANCELLED','already_processed',false,
    'credits_refunded',v_refund,
    'refund_type',case when v_promotion.payment_method='CREDITS' then 'CREDIT_REFUND' when v_promotion.payment_method='MPESA' and v_promotion.paid_at is not null then 'MPESA_REFUND' else 'NO_REFUND' end,
    'external_reference',v_external_reference
  );
end;
$$;
revoke all on function public.admin_cancel_business_promotion(uuid,text,text) from public,anon,authenticated;
grant execute on function public.admin_cancel_business_promotion(uuid,text,text) to authenticated;

create or replace function public.prevent_business_promotion_cancellation_mutation()
returns trigger language plpgsql set search_path=pg_catalog,public,pg_temp as $$
begin raise exception 'BUSINESS_PROMOTION_CANCELLATION_IMMUTABLE' using errcode='23514'; end;
$$;
revoke all on function public.prevent_business_promotion_cancellation_mutation() from public,anon,authenticated;
drop trigger if exists business_promotion_cancellations_immutable on public.business_promotion_cancellations;
create trigger business_promotion_cancellations_immutable
before update or delete on public.business_promotion_cancellations
for each row execute function public.prevent_business_promotion_cancellation_mutation();

-- 2. Only deliverable surface/slot pairs may be active in the paid catalogue.
-- NOT VALID keeps legacy rows readable; every new or updated row is checked.
alter table public.ad_products drop constraint if exists ad_products_paid_surface_slot_pair_f408;
alter table public.ad_products add constraint ad_products_paid_surface_slot_pair_f408
  check (not active or access_type<>'PAID' or (placement is not null and slot is not null and (
      (placement='HOME' and slot in ('HERO','BILLBOARD','EXCLUSIVE')) or
      (placement='DIRECTORY' and slot in ('BILLBOARD','FEATURED','INFEED','CONTEXT')) or
      (placement='MARKETPLACE' and slot in ('BILLBOARD','FEATURED','EXCLUSIVE','INFEED')) or
      (placement='OPPORTUNITIES' and slot in ('BILLBOARD','FEATURED','INFEED'))
    ))) not valid;
alter table public.partner_ad_products drop constraint if exists partner_ad_products_public_surface_slot_pair_f408;
alter table public.partner_ad_products add constraint partner_ad_products_public_surface_slot_pair_f408
  check (not active or surface='PARTNER_INTELLIGENCE' or (surface is not null and slot is not null and (
      (surface='HOME' and slot in ('HERO','BILLBOARD','EXCLUSIVE')) or
      (surface='DIRECTORY' and slot in ('BILLBOARD','FEATURED','INFEED','CONTEXT')) or
      (surface='MARKETPLACE' and slot in ('BILLBOARD','FEATURED','EXCLUSIVE','INFEED')) or
      (surface='OPPORTUNITIES' and slot in ('BILLBOARD','FEATURED','INFEED'))
    ))) not valid;

-- 3. A purchase with credits must record the slot, or the campaign is never shown.
do $migration$
declare
  v_definition text:=pg_get_functiondef('public.purchase_promotion_with_credits(uuid,uuid,uuid,text,timestamptz,text[],text[])'::regprocedure);
begin
  -- Production has both the legacy 5-argument and current 7-argument overload.
  -- The 7-argument function is the one used by the application.
  if position('placement,slot,status' in replace(v_definition,' ',''))=0 then
    if position('placement,status,starts_at' in replace(v_definition,' ',''))=0 then
      raise exception 'ADVERTISING_FORWARD_SLOT_COLUMNS_NOT_FOUND';
    end if;
    v_definition:=replace(v_definition,
      'business_id,listing_id,title,placement,status,starts_at,ends_at,budget,currency,',
      'business_id,listing_id,title,placement,slot,status,starts_at,ends_at,budget,currency,');
    v_definition:=replace(v_definition,
      'v_product.placement,''ACTIVE'',p_starts_at',
      'v_product.placement,v_product.slot,''ACTIVE'',p_starts_at');
    -- Also accept the previous conditional-status implementation.
    v_definition:=replace(v_definition,
      'v_product.placement,case when',
      'v_product.placement,v_product.slot,case when');
    if position('v_product.placement,v_product.slot' in replace(v_definition,' ',''))=0 then
      raise exception 'ADVERTISING_FORWARD_SLOT_VALUES_NOT_FOUND';
    end if;
    execute v_definition;
  end if;
end
$migration$;
update public.business_promotions bp set slot=p.slot
from public.ad_products p
where p.id=bp.ad_product_id and bp.slot is null and p.slot is not null and bp.placement=p.placement
  and bp.status in ('PENDING','ACTIVE','PAUSED');

-- 4. An approved and paid partner campaign can be activated once its period starts.
do $migration$
declare
  v_signature regprocedure;
  v_definition text;
  v_anchor constant text:=$a$elsif v_campaign.status='ACTIVE' and p_new_status='PAUSED' then$a$;
begin
  -- Production has the two-argument RPC; the reconstructed ledger can contain
  -- the later three-argument form. Harden whichever signature actually exists.
  v_signature:=coalesce(
    to_regprocedure('public.admin_transition_partner_ad_campaign(uuid,text)'),
    to_regprocedure('public.admin_transition_partner_ad_campaign(uuid,text,text)')
  );
  if v_signature is null then raise exception 'ADVERTISING_PARTNER_CAMPAIGN_RPC_MISSING'; end if;
  v_definition:=pg_get_functiondef(v_signature);
  if position('CAMPAIGN_START_DATE_NOT_REACHED' in v_definition)=0 then
    if position(v_anchor in v_definition)=0 then raise exception 'ADVERTISING_FORWARD_ACTIVATION_NOT_FOUND'; end if;
    v_definition:=replace(v_definition,v_anchor,$g$elsif v_campaign.status='APPROVED' and p_new_status='ACTIVE' then
    if v_payment_status is distinct from 'PAID' then raise exception 'CAMPAIGN_PAYMENT_NOT_SETTLED' using errcode='23514'; end if;
    if v_campaign.starts_at is null or v_campaign.starts_at>now() then raise exception 'CAMPAIGN_START_DATE_NOT_REACHED' using errcode='23514'; end if;
    if v_campaign.ends_at is null or v_campaign.ends_at<=now() then raise exception 'ADVERTISING_CAMPAIGN_WINDOW_CLOSED' using errcode='23514'; end if;
  $g$||v_anchor);
    execute v_definition;
  end if;
end
$migration$;

-- 5. The same pairs are required before charging or activating, and a paused
-- campaign keeps the inventory it reserved.
do $migration$
declare
  v_rule record;
  v_definition text;
begin
  for v_rule in select * from (values
    ('public.purchase_promotion_with_credits(uuid,uuid,uuid,text,timestamptz,text[],text[])',
     $a$if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;$a$,
     $g$
  if v_product.placement is null or v_product.slot is null or not (
      (v_product.placement='HOME' and v_product.slot in ('HERO','BILLBOARD','EXCLUSIVE')) or
      (v_product.placement='DIRECTORY' and v_product.slot in ('BILLBOARD','FEATURED','INFEED','CONTEXT')) or
      (v_product.placement='MARKETPLACE' and v_product.slot in ('BILLBOARD','FEATURED','EXCLUSIVE','INFEED')) or
      (v_product.placement='OPPORTUNITIES' and v_product.slot in ('BILLBOARD','FEATURED','INFEED'))
    ) then raise exception 'PRODUCT_NOT_DELIVERABLE'; end if;$g$,
     'PRODUCT_NOT_DELIVERABLE'),
    ('public.request_promotion_with_mpesa(uuid,uuid,uuid,text,timestamptz,text[],text[])',
     $a$if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;$a$,
     $g$
  if v_product.placement is null or v_product.slot is null or not (
      (v_product.placement='HOME' and v_product.slot in ('HERO','BILLBOARD','EXCLUSIVE')) or
      (v_product.placement='DIRECTORY' and v_product.slot in ('BILLBOARD','FEATURED','INFEED','CONTEXT')) or
      (v_product.placement='MARKETPLACE' and v_product.slot in ('BILLBOARD','FEATURED','EXCLUSIVE','INFEED')) or
      (v_product.placement='OPPORTUNITIES' and v_product.slot in ('BILLBOARD','FEATURED','INFEED'))
    ) then raise exception 'PRODUCT_NOT_DELIVERABLE'; end if;$g$,
     'PRODUCT_NOT_DELIVERABLE'),
    (coalesce(
       to_regprocedure('public.admin_transition_partner_ad_campaign(uuid,text)')::text,
       to_regprocedure('public.admin_transition_partner_ad_campaign(uuid,text,text)')::text
     ),
     $a$if not found then raise exception 'CAMPAIGN_NOT_FOUND' using errcode='P0002'; end if;$a$,
     $g$
  if p_new_status='ACTIVE' and (v_campaign.surface is null or v_campaign.slot is null or not (
      (v_campaign.surface='HOME' and v_campaign.slot in ('HERO','BILLBOARD','EXCLUSIVE')) or
      (v_campaign.surface='DIRECTORY' and v_campaign.slot in ('BILLBOARD','FEATURED','INFEED','CONTEXT')) or
      (v_campaign.surface='MARKETPLACE' and v_campaign.slot in ('BILLBOARD','FEATURED','EXCLUSIVE','INFEED')) or
      (v_campaign.surface='OPPORTUNITIES' and v_campaign.slot in ('BILLBOARD','FEATURED','INFEED'))
    )) then raise exception 'AD_PRODUCT_NOT_DELIVERABLE'; end if;$g$,
     'AD_PRODUCT_NOT_DELIVERABLE')
  ) as r(signature,anchor,guard,marker) loop
    v_definition:=pg_get_functiondef(v_rule.signature::regprocedure);
    if position(v_rule.marker in v_definition)=0 then
      if position(v_rule.anchor in v_definition)=0 then
        raise exception 'ADVERTISING_FORWARD_ANCHOR_NOT_FOUND: %',v_rule.signature;
      end if;
      v_definition:=replace(v_definition,v_rule.anchor,v_rule.anchor||v_rule.guard);
    end if;
    if v_rule.signature like '%promotion_with_%' then
      v_definition:=replace(v_definition,$a$bp.status in ('PENDING','ACTIVE')$a$,$a$bp.status in ('PENDING','ACTIVE','PAUSED')$a$);
      if position($a$'PAUSED'$a$ in v_definition)=0 then
        raise exception 'ADVERTISING_FORWARD_CAPACITY_NOT_FOUND: %',v_rule.signature;
      end if;
    end if;
    execute v_definition;
  end loop;
end
$migration$;
