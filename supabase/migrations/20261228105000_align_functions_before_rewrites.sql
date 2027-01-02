-- Production has functions whose text was changed outside the repository. The
-- migrations after this one edit them by replacing exact fragments, and stop when
-- a fragment is not there. Restore the repository's text first, as it stands at
-- this point of the history, so that those edits apply whatever production holds.
-- Generated with pg_get_functiondef() from the rebuilt release, without the retired
-- portal flag, whose column no longer exists.
CREATE OR REPLACE FUNCTION private.admin_save_mpesa_gateway_config_internal(p_config jsonb, p_api_key text DEFAULT NULL::text, p_public_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'auth', 'vault', 'pg_temp'
AS $function$
declare
  v_user uuid := auth.uid();
  v_old private.mpesa_gateway_config%rowtype;
  v_api_id uuid;
  v_public_id uuid;
  v_env text;
  v_url text;
  v_fields text[] := '{}';
begin
  if v_user is null or not exists (
    select 1 from public.platform_members
    where user_id=v_user and role='super_admin' and active=true
  ) then raise exception 'SUPER_ADMIN_REQUIRED'; end if;
  if jsonb_typeof(p_config) <> 'object' then raise exception 'INVALID_CONFIGURATION'; end if;

  v_env := coalesce(p_config->>'environment','sandbox');
  v_url := trim(coalesce(p_config->>'api_base_url',''));
  if v_env not in ('sandbox','production') then raise exception 'INVALID_MPESA_ENVIRONMENT'; end if;
  if v_url !~ '^https?://[^/]+$' then raise exception 'INVALID_MPESA_BASE_URL'; end if;
  if v_env='production' and v_url !~ '^https://' then raise exception 'PRODUCTION_REQUIRES_HTTPS'; end if;
  if v_env='sandbox' and split_part(split_part(v_url,'://',2),'/',1) <> 'api.sandbox.vm.co.mz' then
    raise exception 'SANDBOX_HOST_MISMATCH';
  end if;
  if length(coalesce(p_config->>'service_provider_code','')) not between 1 and 12
     or coalesce(p_config->>'service_provider_code','') !~ '^[0-9]+$' then raise exception 'INVALID_SHORTCODE'; end if;
  if coalesce(p_config->>'c2b_path','') !~ '^/[A-Za-z0-9/_-]+/$'
     or coalesce(p_config->>'status_path','') !~ '^/[A-Za-z0-9/_-]+/$' then raise exception 'INVALID_API_PATH'; end if;
  if coalesce(p_config->>'origin','') !~ '^[A-Za-z0-9.*_-]+$' then raise exception 'INVALID_ORIGIN'; end if;
  if coalesce((p_config->>'c2b_port')::integer,0) not between 1 and 65535
     or coalesce((p_config->>'status_port')::integer,0) not between 1 and 65535 then raise exception 'INVALID_API_PORT'; end if;
  if coalesce((p_config->>'timeout_ms')::integer,15000) not between 3000 and 60000 then raise exception 'INVALID_TIMEOUT'; end if;
  if nullif(p_config->>'response_url','') is not null
     and (p_config->>'response_url') !~ '^https://' then raise exception 'RESPONSE_URL_REQUIRES_HTTPS'; end if;
  if nullif(p_config->>'sandbox_test_msisdn','') is not null
     and (p_config->>'sandbox_test_msisdn') !~ '^2588[2-9][0-9]{7}$' then raise exception 'INVALID_TEST_MSISDN'; end if;
  if p_api_key is not null and p_api_key <> '' and length(p_api_key) <> 32 then raise exception 'INVALID_MPESA_API_KEY_LENGTH'; end if;
  if p_public_key is not null and p_public_key <> '' and length(regexp_replace(p_public_key,'\s','','g')) < 100 then raise exception 'INVALID_MPESA_PUBLIC_KEY'; end if;

  select * into v_old from private.mpesa_gateway_config where singleton=true for update;
  v_api_id := v_old.api_key_secret_id;
  v_public_id := v_old.public_key_secret_id;
  if p_api_key is not null and p_api_key <> '' then
    if v_api_id is null then
      v_api_id := vault.create_secret(p_api_key,'mozempresas_mpesa_api_key','M-Pesa API Key; secret, never return to clients');
    else
      perform vault.update_secret(v_api_id,p_api_key,'mozempresas_mpesa_api_key','M-Pesa API Key; secret, never return to clients');
    end if;
    v_fields := array_append(v_fields,'api_key');
  end if;
  if p_public_key is not null and p_public_key <> '' then
    if v_public_id is null then
      v_public_id := vault.create_secret(regexp_replace(p_public_key,'\s','','g'),'mozempresas_mpesa_public_key','M-Pesa X.509 RSA Public Key; secret, never return to clients');
    else
      perform vault.update_secret(v_public_id,regexp_replace(p_public_key,'\s','','g'),'mozempresas_mpesa_public_key','M-Pesa X.509 RSA Public Key; secret, never return to clients');
    end if;
    v_fields := array_append(v_fields,'public_key');
  end if;
  if v_api_id is null or v_public_id is null then raise exception 'MPESA_CREDENTIALS_REQUIRED'; end if;

  insert into private.mpesa_gateway_config(
    singleton,environment,api_base_url,c2b_port,status_port,c2b_path,status_path,origin,
    service_provider_code,response_url,timeout_ms,sandbox_test_enabled,sandbox_test_msisdn,
    sandbox_test_amount,api_key_secret_id,public_key_secret_id,configured,updated_by,updated_at
  ) values (
    true,v_env,v_url,(p_config->>'c2b_port')::integer,(p_config->>'status_port')::integer,
    p_config->>'c2b_path',p_config->>'status_path',p_config->>'origin',
    p_config->>'service_provider_code',nullif(p_config->>'response_url',''),
    coalesce((p_config->>'timeout_ms')::integer,15000),
    coalesce((p_config->>'sandbox_test_enabled')::boolean,false),
    nullif(p_config->>'sandbox_test_msisdn',''),
    coalesce((p_config->>'sandbox_test_amount')::numeric,10),
    v_api_id,v_public_id,true,v_user,now()
  )
  on conflict (singleton) do update set
    environment=excluded.environment,api_base_url=excluded.api_base_url,
    c2b_port=excluded.c2b_port,status_port=excluded.status_port,
    c2b_path=excluded.c2b_path,status_path=excluded.status_path,origin=excluded.origin,
    service_provider_code=excluded.service_provider_code,response_url=excluded.response_url,
    timeout_ms=excluded.timeout_ms,sandbox_test_enabled=excluded.sandbox_test_enabled,
    sandbox_test_msisdn=excluded.sandbox_test_msisdn,sandbox_test_amount=excluded.sandbox_test_amount,
    api_key_secret_id=excluded.api_key_secret_id,public_key_secret_id=excluded.public_key_secret_id,
    configured=true,updated_by=v_user,updated_at=now();
  v_fields := v_fields || array['environment','gateway','ports','paths','origin','shortcode','callback','test_policy'];
  insert into private.mpesa_gateway_config_audit(actor_user_id,environment,changed_fields)
  values(v_user,v_env,v_fields);
  return public.admin_get_mpesa_gateway_config();
end
$function$
;

CREATE OR REPLACE FUNCTION public.admin_cancel_partner_ad_campaign(p_campaign_id uuid, p_reason text, p_external_refund_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
 v_actor uuid:=auth.uid(); v_campaign public.partner_ad_campaigns%rowtype; v_order public.partner_ad_payment_orders%rowtype;
 v_wallet public.business_credit_wallets%rowtype; v_payment public.financial_payments%rowtype; v_adjustment uuid; v_reference text:=nullif(trim(coalesce(p_external_refund_reference,'')), '');
 v_paid_at timestamptz; v_activation_deadline timestamptz;
begin
 if v_actor is null or not exists(select 1 from public.platform_members pm where pm.user_id=v_actor and pm.active=true and pm.role='super_admin') then raise exception 'FORBIDDEN'; end if;
 if length(trim(coalesce(p_reason,''))) not between 8 and 1000 then raise exception 'INVALID_CANCELLATION_REASON'; end if;
 select * into v_campaign from public.partner_ad_campaigns where id=p_campaign_id for update;
 if not found then raise exception 'CAMPAIGN_NOT_FOUND'; end if;
 -- Idempotency takes precedence over the terminal campaign-state guard:
 -- a repeated refund must return the stable already-refunded outcome.
 if exists(select 1 from public.partner_ad_payment_adjustments where campaign_id=p_campaign_id) then
   raise exception 'CAMPAIGN_ALREADY_REFUNDED';
 end if;
 if v_campaign.status not in ('APPROVED','ACTIVE','PAUSED') then raise exception 'CANCELLATION_NOT_ALLOWED'; end if;
 select * into v_order from public.partner_ad_payment_orders where campaign_id=p_campaign_id for update;
 if not found or v_order.status<>'PAID' then raise exception 'CAMPAIGN_NOT_SETTLED'; end if;
 select * into v_payment from public.financial_payments where id=v_order.financial_payment_id for update;
 if not found or v_payment.status<>'CONFIRMED'
   or v_payment.method is distinct from v_order.payment_method
   or v_payment.partner_account_id is distinct from v_order.account_id
   or v_payment.amount_mzn is distinct from v_order.amount_mzn then
   raise exception 'CAMPAIGN_PAYMENT_NOT_CONFIRMED';
 end if;
 if exists(select 1 from public.partner_ad_payment_adjustments where order_id=v_order.id) then raise exception 'CAMPAIGN_ALREADY_REFUNDED'; end if;
 if v_order.payment_method='BANK_TRANSFER' and v_campaign.status='APPROVED' then
   select coalesce(fp.confirmed_at,fp.verified_at,fp.created_at) into v_paid_at
   from public.financial_payments fp where fp.id=v_order.financial_payment_id and fp.status in ('CONFIRMED','REFUNDED');
   v_activation_deadline:=v_paid_at+interval '24 hours';
   if v_paid_at is null or now()<v_activation_deadline then raise exception 'BANK_TRANSFER_ACTIVATION_WINDOW_NOT_EXPIRED'; end if;
 elsif v_campaign.starts_at is not null and v_campaign.starts_at<=now()
   and not (v_campaign.status='APPROVED' and v_campaign.ends_at is not null and v_campaign.ends_at<=now()) then
  raise exception 'CANCELLATION_NOT_ALLOWED';
 end if;
 if v_order.payment_method='CREDITS' then
  if v_order.business_id is null then raise exception 'PARTNER_CREDIT_WALLET_NOT_LINKED'; end if;
  select * into v_wallet from public.business_credit_wallets where business_id=v_order.business_id for update;
  if not found then raise exception 'PARTNER_CREDIT_WALLET_NOT_FOUND'; end if;
  update public.business_credit_wallets set balance_credits=balance_credits+v_order.credits_charged,updated_at=now() where id=v_wallet.id;
  insert into public.credit_transactions(wallet_id,type,credits,amount_mzn,reference_type,reference_id,description) values(v_wallet.id,'REFUND',v_order.credits_charged,v_order.amount_mzn,'PARTNER_AD_CAMPAIGN',p_campaign_id,'Estorno de publicidade: '||v_campaign.title);
  insert into public.partner_ad_payment_adjustments(order_id,campaign_id,account_id,adjustment_type,amount_mzn,credits,reason,actor_user_id) values(v_order.id,p_campaign_id,v_order.account_id,'CREDIT_REFUND',v_order.amount_mzn,v_order.credits_charged,trim(p_reason),v_actor) returning id into v_adjustment;
 elsif v_order.payment_method in ('MPESA','BANK_TRANSFER') then
  if v_reference is null or length(v_reference)<4 or length(v_reference)>160 then raise exception 'EXTERNAL_REFUND_REFERENCE_REQUIRED'; end if;
  if v_reference in (v_order.provider_transaction_id,v_order.payment_reference)
    or exists (
      select 1 from public.financial_payments fp
      where fp.reference=v_reference or fp.provider_transaction_id=v_reference
    ) then raise exception 'INVALID_EXTERNAL_REFUND_REFERENCE'; end if;
  insert into public.partner_ad_payment_adjustments(order_id,campaign_id,account_id,adjustment_type,amount_mzn,credits,external_refund_reference,reason,actor_user_id)
  values(v_order.id,p_campaign_id,v_order.account_id,case when v_order.payment_method='MPESA' then 'MPESA_REFUND' else 'BANK_TRANSFER_REFUND' end,v_order.amount_mzn,0,v_reference,trim(p_reason),v_actor) returning id into v_adjustment;
 else raise exception 'UNSUPPORTED_PAYMENT_METHOD'; end if;
 update public.financial_payments set status='REFUNDED' where id=v_order.financial_payment_id and status='CONFIRMED';
 update public.financial_documents set status='VOID' where id=v_order.financial_document_id and status in ('ISSUED','PAID');
 update public.partner_ad_payment_orders set status='REFUNDED',external_refund_reference=v_reference,updated_at=now() where id=v_order.id;
 perform set_config('app.partner_ad_campaign_reason',trim(p_reason),true);
 update public.partner_ad_campaigns set status='CANCELLED',updated_at=now() where id=p_campaign_id;
 return jsonb_build_object('adjustment_id',v_adjustment,'refund_type',case when v_order.payment_method='CREDITS' then 'CREDIT_REFUND' when v_order.payment_method='MPESA' then 'MPESA_REFUND' else 'BANK_TRANSFER_REFUND' end,'credits_refunded',v_order.credits_charged,'external_reference',v_reference,'activation_deadline',v_activation_deadline);
end; $function$
;

CREATE OR REPLACE FUNCTION public.admin_confirm_partner_bank_transfer(p_payment_id uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
 v_payment public.financial_payments%rowtype; v_campaign_total numeric(14,2); v_campaign_price numeric(14,2); v_campaign_status text; v_campaign_account uuid;
 v_document_amount numeric(14,2); v_document_paid numeric(14,2); v_document_status text; v_document_account uuid; v_order public.partner_ad_payment_orders%rowtype;
begin
 if auth.uid() is null or not public.is_super_admin() then raise exception 'FORBIDDEN'; end if;
 select * into v_payment from public.financial_payments where id=p_payment_id for update;
 if not found then raise exception 'PAYMENT_NOT_FOUND'; end if;
 if v_payment.method<>'BANK_TRANSFER' then raise exception 'INVALID_PAYMENT_METHOD'; end if;
 if v_payment.status<>'PENDING' then raise exception 'PAYMENT_NOT_PENDING'; end if;
 if v_payment.expires_at is null or v_payment.expires_at<=now() then raise exception 'BANK_TRANSFER_CONFIRMATION_EXPIRED'; end if;
 if v_payment.document_id is not null then
  select amount_mzn,status,partner_account_id into v_document_amount,v_document_status,v_document_account from public.financial_documents where id=v_payment.document_id for update;
  if not found then raise exception 'FINANCIAL_DOCUMENT_NOT_FOUND'; end if;
  if v_document_account is distinct from v_payment.partner_account_id then raise exception 'FINANCIAL_DOCUMENT_PARTNER_MISMATCH'; end if;
  if v_document_status<>'ISSUED' then raise exception 'FINANCIAL_DOCUMENT_NOT_PAYABLE'; end if;
 end if;
 if v_payment.campaign_id is not null then
  select * into v_order from public.partner_ad_payment_orders where campaign_id=v_payment.campaign_id for update;
  if not found or v_order.payment_method<>'BANK_TRANSFER' or v_order.status<>'PENDING' or v_order.financial_payment_id is distinct from p_payment_id or v_order.amount_mzn<>v_payment.amount_mzn or v_order.account_id is distinct from v_payment.partner_account_id then raise exception 'CAMPAIGN_PAYMENT_ORDER_MISMATCH'; end if;
    if v_order.proof_path is null or not exists (
      select 1 from storage.objects so
      where so.bucket_id='partner-payment-proofs' and so.name=v_order.proof_path
    ) then raise exception 'BANK_TRANSFER_PROOF_REQUIRED'; end if;
 end if;
 update public.financial_payments set status='CONFIRMED',verified_by=auth.uid(),verified_at=now(),confirmed_at=now(),verification_notes=nullif(trim(p_notes),'') where id=p_payment_id;
 if v_payment.document_id is not null then
  select coalesce(sum(amount_mzn),0) into v_document_paid from public.financial_payments where document_id=v_payment.document_id and status='CONFIRMED';
  if v_document_paid>v_document_amount then raise exception 'FINANCIAL_DOCUMENT_OVERPAID'; end if;
  if v_document_paid=v_document_amount then update public.financial_documents set status='PAID' where id=v_payment.document_id; end if;
 end if;
 if v_payment.campaign_id is not null then
  select price_mzn,status,account_id into v_campaign_price,v_campaign_status,v_campaign_account from public.partner_ad_campaigns where id=v_payment.campaign_id for update;
  if not found then raise exception 'CAMPAIGN_NOT_FOUND'; end if;
  if v_campaign_account is distinct from v_payment.partner_account_id then raise exception 'CAMPAIGN_PARTNER_MISMATCH'; end if;
  select coalesce(sum(amount_mzn),0) into v_campaign_total from public.financial_payments where campaign_id=v_payment.campaign_id and status='CONFIRMED';
  if v_campaign_total<>v_order.amount_mzn then raise exception 'CAMPAIGN_PAYMENT_AMOUNT_MISMATCH'; end if;
  update public.partner_ad_payment_orders set status='PAID',confirmed_at=now(),updated_at=now() where id=v_order.id;
  begin
    insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
  select members.user_id,'ADVERTISING','Transferência bancária confirmada',
    'A transferência bancária da campanha "'||left(c.title,120)||'" foi confirmada. A campanha aguarda activação dentro do período contratado.',
    'PARTNER_AD_CAMPAIGN',c.id
  from public.partner_ad_campaigns c
  join public.partner_account_members members on members.account_id=c.account_id
    where c.id=v_payment.campaign_id and members.active=true and members.user_id is not null;
  exception when others then
    raise warning 'F398 notification failed for campaign %: %',v_payment.campaign_id,sqlerrm;
  end;
  if v_campaign_status='REQUESTED' then update public.partner_ad_campaigns set status='APPROVED',updated_at=now() where id=v_payment.campaign_id; end if;
 end if;
 return jsonb_build_object('payment_id',p_payment_id,'status','CONFIRMED','campaign_id',v_payment.campaign_id,'campaign_paid_amount',coalesce(v_campaign_total,0),'campaign_price',v_campaign_price,'document_id',v_payment.document_id,'document_paid_amount',coalesce(v_document_paid,0),'document_amount',v_document_amount);
end; $function$
;

CREATE OR REPLACE FUNCTION public.admin_create_partner_ad_campaign_bank_transfer(p_account_id uuid, p_product_id uuid, p_contract_id uuid, p_title text, p_objective text, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_price_mzn numeric, p_assigned_operations_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp', 'pg_temp'
AS $function$
declare v_actor uuid:=auth.uid(); v_product public.partner_ad_products%rowtype; v_campaign uuid; v_order uuid; v_reference text; v_existing integer;
begin
 if v_actor is null or not public.is_super_admin() then raise exception 'FORBIDDEN'; end if;
 if nullif(trim(coalesce(p_title,'')),'') is null or length(trim(p_title))>180 then raise exception 'INVALID_CAMPAIGN_TITLE'; end if;
 if p_price_mzn is null or p_price_mzn<=0 then raise exception 'INVALID_CAMPAIGN_PRICE'; end if;
 if p_starts_at is null or p_ends_at is null or p_starts_at<now() or p_ends_at<=p_starts_at then raise exception 'INVALID_CAMPAIGN_DATES'; end if;
 if not exists(select 1 from public.partner_accounts a where a.id=p_account_id and a.status='ACTIVE') then raise exception 'PARTNER_ACCOUNT_INACTIVE'; end if;
 if p_contract_id is not null and not exists(select 1 from public.partner_contracts c where c.id=p_contract_id and c.account_id=p_account_id) then raise exception 'CONTRACT_PARTNER_MISMATCH'; end if;
 if p_assigned_operations_user_id is not null and not exists(select 1 from public.platform_members pm where pm.user_id=p_assigned_operations_user_id and pm.active=true) then raise exception 'INVALID_OPERATIONS_ASSIGNEE'; end if;
 select * into v_product from public.partner_ad_products where id=p_product_id and active=true for update;
 if not found then raise exception 'AD_PRODUCT_NOT_AVAILABLE'; end if;
 if v_product.price_mzn is not null and v_product.price_mzn<>p_price_mzn then raise exception 'FIXED_PRODUCT_PRICE_CANNOT_BE_OVERRIDDEN'; end if;
 if extract(epoch from (p_ends_at-p_starts_at))/86400>v_product.duration_days then raise exception 'CAMPAIGN_EXCEEDS_PRODUCT_DURATION'; end if;
 select count(*) into v_existing from public.partner_ad_campaigns c where c.product_id=p_product_id and c.status in ('REQUESTED','APPROVED','ACTIVE','PAUSED') and c.starts_at<p_ends_at and c.ends_at>p_starts_at;
 if v_existing>=greatest(v_product.capacity,1) then raise exception 'AD_SPACE_UNAVAILABLE'; end if;
 insert into public.partner_ad_campaigns(account_id,product_id,contract_id,title,objective,starts_at,ends_at,price_mzn,status,request_source,created_by_internal_user_id,assigned_operations_user_id,surface,slot,creative_type,campaign_mode,priority,bid_mzn,frequency_cap,targeting,impression_goal,impressions_count,clicks_count,campaign_kind,bid_cpm,target_interests,target_locations,payment_method_preference)
 values(p_account_id,p_product_id,p_contract_id,trim(p_title),nullif(trim(p_objective),''),p_starts_at,p_ends_at,p_price_mzn,'REQUESTED','BACKOFFICE',v_actor,p_assigned_operations_user_id,v_product.surface,v_product.slot,'TEXT','GUARANTEED',70,0,2,'{}'::jsonb,null,0,0,'GUARANTEED',0,'{}'::text[],'{}'::text[],'MPESA') returning id into v_campaign;
 v_reference:='BACKOFFICE_PARTNER_AD:'||replace(gen_random_uuid()::text,'-','');
 insert into public.partner_ad_payment_orders(campaign_id,account_id,business_id,amount_mzn,payment_method,credits_charged,status,payment_reference,created_by)
 values(v_campaign,p_account_id,null,p_price_mzn,'BANK_TRANSFER',0,'PENDING',v_reference,v_actor) returning id into v_order;
 return jsonb_build_object('campaign_id',v_campaign,'order_id',v_order,'payment_reference',v_reference);
end; $function$
;

CREATE OR REPLACE FUNCTION public.admin_get_mpesa_gateway_config()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'auth', 'pg_temp'
AS $function$
declare v_user uuid:=auth.uid(); v_cfg private.mpesa_gateway_config%rowtype;
begin
 if v_user is null or not exists(select 1 from public.platform_members where user_id=v_user and role='super_admin' and active=true) then raise exception 'SUPER_ADMIN_REQUIRED'; end if;
 select * into v_cfg from private.mpesa_gateway_config where singleton=true;
 if not found then
  return jsonb_build_object('configured',false,'environment','sandbox','api_base_url','http://api.sandbox.vm.co.mz',
   'c2b_port',18352,'status_port',18353,'c2b_path','/ipg/v1x/c2bPayment/singleStage/',
   'status_path','/ipg/v1x/queryTransactionStatus/','origin','developer.mpesa.vm.co.mz',
   'service_provider_code','902809','timeout_ms',15000,'sandbox_test_enabled',false,
   'sandbox_test_msisdn',null,'sandbox_test_amount',500,'has_api_key',false,'has_public_key',false);
 end if;
 return jsonb_build_object('configured',v_cfg.configured,'environment',v_cfg.environment,'api_base_url',v_cfg.api_base_url,
  'c2b_port',v_cfg.c2b_port,'status_port',v_cfg.status_port,'c2b_path',v_cfg.c2b_path,'status_path',v_cfg.status_path,
  'origin',v_cfg.origin,'service_provider_code',v_cfg.service_provider_code,'response_url',v_cfg.response_url,
  'timeout_ms',v_cfg.timeout_ms,'sandbox_test_enabled',v_cfg.sandbox_test_enabled,
  'sandbox_test_msisdn',v_cfg.sandbox_test_msisdn,'sandbox_test_amount',v_cfg.sandbox_test_amount,
  'has_api_key',v_cfg.api_key_secret_id is not null,'has_public_key',v_cfg.public_key_secret_id is not null,
  'updated_at',v_cfg.updated_at);
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_issue_partner_invoice(p_account_id uuid, p_contract_id uuid, p_engagement_id uuid, p_campaign_id uuid, p_document_number text, p_amount_mzn numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp', 'pg_temp'
AS $function$
declare v_actor uuid:=auth.uid(); v_document uuid; v_order public.partner_ad_payment_orders%rowtype;
begin
 if v_actor is null or not public.is_super_admin() then raise exception 'FORBIDDEN'; end if;
 if p_amount_mzn is null or p_amount_mzn<=0 or length(trim(coalesce(p_document_number,'')))<3 then raise exception 'INVALID_INVOICE'; end if;
 if not exists(select 1 from public.partner_accounts a where a.id=p_account_id) then raise exception 'PARTNER_ACCOUNT_NOT_FOUND'; end if;
 if p_contract_id is not null and not exists(select 1 from public.partner_contracts c where c.id=p_contract_id and c.account_id=p_account_id) then raise exception 'CONTRACT_PARTNER_MISMATCH'; end if;
 if p_engagement_id is not null and not exists(select 1 from public.partner_service_engagements e where e.id=p_engagement_id and e.account_id=p_account_id) then raise exception 'ENGAGEMENT_PARTNER_MISMATCH'; end if;
 if p_campaign_id is not null then
  if not exists(select 1 from public.partner_ad_campaigns c where c.id=p_campaign_id and c.account_id=p_account_id) then raise exception 'CAMPAIGN_PARTNER_MISMATCH'; end if;
  select * into v_order from public.partner_ad_payment_orders where campaign_id=p_campaign_id for update;
  if not found or v_order.status<>'PENDING' or v_order.payment_method<>'BANK_TRANSFER' then raise exception 'CAMPAIGN_PAYMENT_ORDER_NOT_PENDING'; end if;
  if v_order.financial_document_id is not null then raise exception 'CAMPAIGN_INVOICE_ALREADY_ISSUED'; end if;
  if v_order.amount_mzn<>p_amount_mzn then raise exception 'CAMPAIGN_INVOICE_AMOUNT_MISMATCH'; end if;
 end if;
 insert into public.financial_documents(partner_account_id,business_id,user_id,issued_by_internal_user_id,contract_id,engagement_id,campaign_id,document_type,document_number,status,amount_mzn,currency,reference_type,reference_id)
 values(p_account_id,null,v_actor,v_actor,p_contract_id,p_engagement_id,p_campaign_id,case when p_campaign_id is not null then 'AD_PURCHASE' else 'INVOICE' end,trim(p_document_number),'ISSUED',p_amount_mzn,'MZN',case when p_campaign_id is not null then 'PARTNER_AD_CAMPAIGN' else 'PARTNER_CONTRACT' end,coalesce(p_campaign_id,p_contract_id))
 returning id into v_document;
 if p_campaign_id is not null then update public.partner_ad_payment_orders set financial_document_id=v_document,updated_at=now() where id=v_order.id; end if;
 return v_document;
end; $function$
;

CREATE OR REPLACE FUNCTION public.admin_partner_execution_renewal_dashboard_f362()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public', 'auth', 'pg_temp'
AS $function$
declare v_result jsonb;
begin
  if auth.uid() is null or not public.has_platform_permission('partners.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;

  select jsonb_build_object(
    'generated_at',now(),
    'engagements_open',(select count(*) from public.partner_service_engagements e where e.status not in ('DELIVERED','CLOSED','CANCELLED')),
    'engagements_overdue',(select count(*) from public.partner_service_engagements e where e.status not in ('DELIVERED','CLOSED','CANCELLED') and e.due_at<now()),
    'engagements_due_7_days',(select count(*) from public.partner_service_engagements e where e.status not in ('DELIVERED','CLOSED','CANCELLED') and e.due_at>=now() and e.due_at<now()+interval '7 days'),
    'engagements_unassigned',(select count(*) from public.partner_service_engagements e where e.status not in ('DELIVERED','CLOSED','CANCELLED') and e.assigned_commercial_user_id is null and e.assigned_operations_user_id is null),
    'reports_pending',(select count(*) from public.partner_report_deliveries r where r.status in ('DRAFT','READY','FAILED')),
    'contracts_expired_active',(select count(*) from public.partner_contracts c where c.status='ACTIVE' and c.ends_on<current_date),
    'contracts_expiring_30_days',(select count(*) from public.partner_contracts c where c.status='ACTIVE' and c.ends_on between current_date and current_date+30),
    'contracts_expiring_90_days',(select count(*) from public.partner_contracts c where c.status='ACTIVE' and c.ends_on between current_date and current_date+90),
    'renewals_in_progress',(select count(*) from public.partner_contracts c where c.status in ('ACTIVE','SUSPENDED') and c.renewal_status='IN_PROGRESS'),
    'engagements',(select coalesce(jsonb_agg(x.item order by x.sort_at asc),'[]'::jsonb) from (
      select jsonb_build_object(
        'id',e.id,'account_id',e.account_id,'account_name',a.name,'title',e.title,'service_type',e.service_type,
        'status',e.status,'received_at',e.received_at,'due_at',e.due_at,
        'assigned_commercial_user_id',e.assigned_commercial_user_id,
        'assigned_operations_user_id',e.assigned_operations_user_id,
        'days_open',greatest(0,(current_date-e.received_at::date)),
        'days_overdue',case when e.due_at<now() then greatest(0,current_date-e.due_at::date) else 0 end
      ) item,coalesce(e.due_at,'infinity'::timestamptz) sort_at
      from public.partner_service_engagements e join public.partner_accounts a on a.id=e.account_id
      where e.status not in ('DELIVERED','CLOSED','CANCELLED')
      order by coalesce(e.due_at,'infinity'::timestamptz),e.received_at limit 150
    ) x),
    'reports',(select coalesce(jsonb_agg(x.item order by x.created_at asc),'[]'::jsonb) from (
      select jsonb_build_object('id',r.id,'account_id',r.account_id,'account_name',a.name,'title',r.title,
        'status',r.status,'delivery_channel',r.delivery_channel,'recipient_count',cardinality(r.recipient_emails),
        'created_at',r.created_at,'period_end',r.period_end) item,r.created_at
      from public.partner_report_deliveries r join public.partner_accounts a on a.id=r.account_id
      where r.status in ('DRAFT','READY','FAILED')
      order by r.created_at limit 100
    ) x),
    'renewals',(select coalesce(jsonb_agg(x.item order by x.ends_on asc nulls last),'[]'::jsonb) from (
      select jsonb_build_object('id',c.id,'account_id',c.account_id,'account_name',a.name,
        'contract_code',c.contract_code,'title',c.title,'status',c.status,'ends_on',c.ends_on,
        'renewal_status',c.renewal_status,'renewal_due_on',c.renewal_due_on,
        'renewal_owner_user_id',c.renewal_owner_user_id,'renewal_notes',c.renewal_notes,
        'days_to_expiry',case when c.ends_on is null then null else c.ends_on-current_date end
      ) item,c.ends_on
      from public.partner_contracts c join public.partner_accounts a on a.id=c.account_id
      where c.status in ('ACTIVE','SUSPENDED')
        and (c.ends_on<=current_date+90 or c.renewal_status<>'NOT_REVIEWED')
      order by c.ends_on nulls last limit 150
    ) x)
  ) into v_result;
  return v_result;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_partner_relationship_action_dashboard_f365()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public', 'auth', 'pg_temp'
AS $function$ declare v jsonb;begin if auth.uid() is null or not public.has_platform_permission('partners.manage') then raise exception 'FORBIDDEN' using errcode='42501';end if;select jsonb_build_object('actions',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'account_id',a.account_id,'account_name',p.name,'title',a.title,'details',a.details,'priority',a.priority,'status',a.status,'owner_user_id',a.owner_user_id,'due_at',a.due_at,'decision',a.decision,'resolution_note',a.resolution_note,'created_at',a.created_at,'updated_at',a.updated_at,'history',coalesce(h.history,'[]'::jsonb)) order by case a.priority when 'CRITICAL' then 1 when 'HIGH' then 2 when 'MEDIUM' then 3 else 4 end,a.due_at nulls last,a.created_at desc) from public.partner_relationship_action_plans a join public.partner_accounts p on p.id=a.account_id left join lateral(select jsonb_agg(jsonb_build_object('event_type',x.event_type,'snapshot',x.snapshot,'note',x.note,'occurred_at',x.occurred_at,'actor_user_id',x.actor_user_id) order by x.occurred_at desc) history from public.partner_relationship_action_history x where x.action_id=a.id) h on true),'[]'::jsonb)) into v;return v;end;$function$
;

CREATE OR REPLACE FUNCTION public.admin_partner_relationship_performance_f364()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public', 'auth', 'pg_temp'
AS $function$
declare v_result jsonb;
begin
 if auth.uid() is null or not public.has_platform_permission('partners.view') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
 with m as (
  select a.id account_id,a.name account_name,a.status account_status,a.operating_model,
   coalesce(e.total,0) engagements_total,coalesce(e.completed,0) engagements_completed,coalesce(e.overdue,0) engagements_overdue,
   coalesce(e.unassigned,0) engagements_unassigned,coalesce(e.late,0) engagements_delivered_late,
   coalesce(r.total,0) reports_total,coalesce(r.delivered,0) reports_delivered,coalesce(r.pending,0) reports_pending,coalesce(r.failed,0) reports_failed,
   coalesce(c.expired,0) contracts_expired_active,coalesce(c.expiring30,0) contracts_expiring_30,coalesce(c.expiring90,0) contracts_expiring_90,coalesce(c.active,0) contracts_active,
   coalesce(n.active,0) active_entitlements,coalesce(ad.active,0) active_campaigns
  from public.partner_accounts a
  left join lateral (select count(*) total,count(*) filter(where status in ('DELIVERED','CLOSED')) completed,
   count(*) filter(where status not in ('DELIVERED','CLOSED','CANCELLED') and due_at<now()) overdue,
   count(*) filter(where status not in ('DELIVERED','CLOSED','CANCELLED') and assigned_commercial_user_id is null and assigned_operations_user_id is null) unassigned,
   count(*) filter(where status in ('DELIVERED','CLOSED') and due_at is not null and delivered_at>due_at) late
   from public.partner_service_engagements where account_id=a.id) e on true
  left join lateral (select count(*) total,count(*) filter(where status='DELIVERED') delivered,
   count(*) filter(where status in ('DRAFT','READY')) pending,count(*) filter(where status='FAILED') failed
   from public.partner_report_deliveries where account_id=a.id) r on true
  left join lateral (select count(*) filter(where status='ACTIVE') active,
   count(*) filter(where status='ACTIVE' and ends_on<current_date) expired,
   count(*) filter(where status='ACTIVE' and ends_on between current_date and current_date+30) expiring30,
   count(*) filter(where status='ACTIVE' and ends_on between current_date and current_date+90) expiring90
   from public.partner_contracts where account_id=a.id) c on true
  left join lateral (select count(*) filter(where status='ACTIVE' and (ends_at is null or ends_at>=now())) active from public.partner_entitlements where account_id=a.id) n on true
  left join lateral (select count(*) filter(where status in ('ACTIVE','SCHEDULED') and (ends_at is null or ends_at>=now())) active from public.partner_ad_campaigns where account_id=a.id) ad on true
 ), x as (
  select m.*,case when engagements_total=0 and reports_total=0 and contracts_active=0 and active_entitlements=0 and active_campaigns=0 then 'INSUFFICIENT_DATA'
   when engagements_overdue>0 or contracts_expired_active>0 or reports_failed>0 then 'CRITICAL'
   when reports_pending>0 or contracts_expiring_30>0 or engagements_unassigned>0 then 'FOLLOW_UP' else 'ON_TRACK' end relationship_status,
   jsonb_strip_nulls(jsonb_build_object('overdue_engagements',nullif(engagements_overdue,0),'expired_active_contracts',nullif(contracts_expired_active,0),
    'failed_reports',nullif(reports_failed,0),'pending_reports',nullif(reports_pending,0),'contracts_expiring_30_days',nullif(contracts_expiring_30,0),
    'unassigned_engagements',nullif(engagements_unassigned,0))) risk_signals from m
 )
 select jsonb_build_object('generated_at',now(),'accounts_total',count(*),
  'accounts_critical',count(*) filter(where relationship_status='CRITICAL'),'accounts_follow_up',count(*) filter(where relationship_status='FOLLOW_UP'),
  'accounts_on_track',count(*) filter(where relationship_status='ON_TRACK'),'accounts_insufficient_data',count(*) filter(where relationship_status='INSUFFICIENT_DATA'),
  'accounts',coalesce(jsonb_agg(jsonb_build_object('account_id',account_id,'account_name',account_name,'account_status',account_status,
   'operating_model',operating_model,'relationship_status',relationship_status,'risk_signals',risk_signals,
   'engagements_total',engagements_total,'engagements_completed',engagements_completed,'engagements_overdue',engagements_overdue,
   'engagements_unassigned',engagements_unassigned,'engagements_delivered_late',engagements_delivered_late,
   'engagement_completion_rate',case when engagements_total>0 then round(100.0*engagements_completed/engagements_total,1) end,
   'reports_total',reports_total,'reports_delivered',reports_delivered,'reports_pending',reports_pending,'reports_failed',reports_failed,
   'report_delivery_rate',case when reports_total>0 then round(100.0*reports_delivered/reports_total,1) end,
   'contracts_active',contracts_active,'contracts_expired_active',contracts_expired_active,'contracts_expiring_30',contracts_expiring_30,
   'contracts_expiring_90',contracts_expiring_90,'active_entitlements',active_entitlements,'active_campaigns',active_campaigns)
   order by case relationship_status when 'CRITICAL' then 1 when 'FOLLOW_UP' then 2 when 'INSUFFICIENT_DATA' then 3 else 4 end,account_name),'[]'::jsonb)
 ) into v_result from x;
 return v_result;
end; $function$
;

CREATE OR REPLACE FUNCTION public.admin_record_partner_bank_transfer(p_account_id uuid, p_amount_mzn numeric, p_reference text, p_bank_name text, p_payer_name text, p_transfer_date date, p_proof_url text, p_contract_id uuid, p_engagement_id uuid, p_campaign_id uuid, p_document_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp', 'pg_temp'
AS $function$
declare v_actor uuid:=auth.uid(); v_payment uuid; v_order public.partner_ad_payment_orders%rowtype; v_document public.financial_documents%rowtype;
begin
 if v_actor is null or not public.is_super_admin() then raise exception 'FORBIDDEN'; end if;
 if p_amount_mzn is null or p_amount_mzn<=0 or length(trim(coalesce(p_reference,'')))<3 then raise exception 'INVALID_BANK_TRANSFER'; end if;
 if not exists(select 1 from public.partner_accounts a where a.id=p_account_id and a.status='ACTIVE') then raise exception 'PARTNER_ACCOUNT_INACTIVE'; end if;
 if p_contract_id is not null and not exists(select 1 from public.partner_contracts c where c.id=p_contract_id and c.account_id=p_account_id) then raise exception 'CONTRACT_PARTNER_MISMATCH'; end if;
 if p_engagement_id is not null and not exists(select 1 from public.partner_service_engagements e where e.id=p_engagement_id and e.account_id=p_account_id) then raise exception 'ENGAGEMENT_PARTNER_MISMATCH'; end if;
 if p_campaign_id is not null then
  if not exists(select 1 from public.partner_ad_campaigns c where c.id=p_campaign_id and c.account_id=p_account_id) then raise exception 'CAMPAIGN_PARTNER_MISMATCH'; end if;
  select * into v_order from public.partner_ad_payment_orders where campaign_id=p_campaign_id for update;
  if not found or v_order.payment_method<>'BANK_TRANSFER' or v_order.status<>'PENDING' then raise exception 'CAMPAIGN_PAYMENT_ORDER_NOT_PENDING'; end if;
  if v_order.financial_payment_id is not null then raise exception 'CAMPAIGN_PAYMENT_ALREADY_RECORDED'; end if;
  if p_amount_mzn<>v_order.amount_mzn then raise exception 'CAMPAIGN_PAYMENT_MUST_BE_FULL'; end if;
 end if;
 if p_document_id is not null then
  select * into v_document from public.financial_documents where id=p_document_id for update;
  if not found or v_document.partner_account_id is distinct from p_account_id or v_document.status<>'ISSUED' then raise exception 'INVALID_PARTNER_INVOICE'; end if;
  if p_campaign_id is not null and (v_document.campaign_id is distinct from p_campaign_id or v_document.amount_mzn<>p_amount_mzn) then raise exception 'CAMPAIGN_INVOICE_MISMATCH'; end if;
 end if;
 insert into public.financial_payments(partner_account_id,business_id,user_id,contract_id,engagement_id,campaign_id,document_id,amount_mzn,currency,method,status,reference,bank_name,payer_name,transfer_date,proof_url)
 values(p_account_id,null,v_actor,p_contract_id,p_engagement_id,p_campaign_id,p_document_id,p_amount_mzn,'MZN','BANK_TRANSFER','PENDING',trim(p_reference),nullif(trim(p_bank_name),''),nullif(trim(p_payer_name),''),p_transfer_date,p_proof_url)
 returning id into v_payment;
 if p_campaign_id is not null then update public.partner_ad_payment_orders set financial_payment_id=v_payment,financial_document_id=coalesce(p_document_id,financial_document_id),updated_at=now() where id=v_order.id; end if;
 return v_payment;
end; $function$
;

CREATE OR REPLACE FUNCTION public.admin_save_mpesa_gateway_config(p_config jsonb, p_api_key text DEFAULT NULL::text, p_public_key text DEFAULT NULL::text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'auth', 'pg_temp'
AS $function$
declare
  v_user uuid := auth.uid();
  v_reason text := nullif(btrim(p_reason), '');
begin
  if v_user is null or not exists (
    select 1 from public.platform_members
    where user_id = v_user and role = 'super_admin' and active = true
  ) then
    raise exception 'SUPER_ADMIN_REQUIRED';
  end if;

  if v_reason is null or length(v_reason) < 8 or length(v_reason) > 500 then
    raise exception 'INVALID_MPESA_CONFIGURATION_REASON';
  end if;

  perform set_config('app.mpesa_config_change_reason', v_reason, true);
  return private.admin_save_mpesa_gateway_config_internal(p_config, p_api_key, p_public_key);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_transition_partner_ad_campaign(p_campaign_id uuid, p_new_status text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_actor uuid:=auth.uid();
  v_campaign public.partner_ad_campaigns%rowtype;
  v_payment_status text;
  v_reason text:=trim(coalesce(p_reason,''));
begin
  if v_actor is null or not exists(
    select 1 from public.platform_members pm
    where pm.user_id=v_actor and pm.active=true and pm.role='super_admin'
  ) then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  if p_campaign_id is null or p_new_status not in ('APPROVED','REJECTED','ACTIVE','PAUSED','ENDED')
    or length(v_reason)<8 or length(v_reason)>500 then
    raise exception 'INVALID_PARTNER_CAMPAIGN_STATUS' using errcode='22023';
  end if;
  select * into v_campaign from public.partner_ad_campaigns where id=p_campaign_id for update;
  if not found then raise exception 'CAMPAIGN_NOT_FOUND' using errcode='P0002'; end if;
  select o.status into v_payment_status from public.partner_ad_payment_orders o
    where o.campaign_id=v_campaign.id order by o.created_at desc limit 1;

  if v_campaign.status='REQUESTED' and p_new_status in ('APPROVED','REJECTED') then
    if p_new_status='REJECTED' and v_payment_status in ('PENDING','PAID') then
      raise exception 'CAMPAIGN_PAYMENT_STILL_PENDING' using errcode='23514';
    end if;
  elsif v_campaign.status='APPROVED' and p_new_status='REJECTED' then
    if v_payment_status in ('PENDING','PAID') then raise exception 'CAMPAIGN_PAYMENT_STILL_PENDING' using errcode='23514'; end if;
  elsif v_campaign.status='ACTIVE' and p_new_status='PAUSED' then
    if v_payment_status is distinct from 'PAID' then raise exception 'CAMPAIGN_PAYMENT_NOT_SETTLED' using errcode='23514'; end if;
  elsif v_campaign.status='PAUSED' and p_new_status='ACTIVE' then
    if v_payment_status is distinct from 'PAID' then raise exception 'CAMPAIGN_PAYMENT_NOT_SETTLED' using errcode='23514'; end if;
  elsif v_campaign.status in ('ACTIVE','PAUSED') and p_new_status='ENDED' then
    if v_payment_status is distinct from 'PAID' then raise exception 'CAMPAIGN_PAYMENT_NOT_SETTLED' using errcode='23514'; end if;
    if v_campaign.ends_at is null or v_campaign.ends_at>now() then raise exception 'CAMPAIGN_END_DATE_NOT_REACHED' using errcode='23514'; end if;
  else
    raise exception 'ADMIN_PARTNER_CAMPAIGN_STATUS_TRANSITION_INVALID' using errcode='23514';
  end if;
  perform set_config('app.partner_ad_campaign_reason',v_reason,true);
  update public.partner_ad_campaigns set status=p_new_status,updated_at=now() where id=v_campaign.id;
  return jsonb_build_object('campaign_id',v_campaign.id,'old_status',v_campaign.status,'new_status',p_new_status);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_update_partner_contract_renewal_f363(p_contract_id uuid, p_renewal_status text, p_renewal_due_on date, p_renewal_owner_user_id uuid, p_renewal_notes text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth', 'pg_temp'
AS $function$
declare
  v_before public.partner_contracts%rowtype;
  v_after public.partner_contracts%rowtype;
  v_actor uuid := auth.uid();
begin
  if v_actor is null or not public.has_platform_permission('partners.contracts.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;

  if p_renewal_status is null or p_renewal_status not in (
    'NOT_REVIEWED','REVIEW_REQUIRED','IN_PROGRESS','RENEWED','NON_RENEWAL'
  ) then
    raise exception 'INVALID_RENEWAL_STATUS' using errcode='22023';
  end if;
  if p_renewal_notes is null or length(trim(p_renewal_notes)) not between 8 and 500 then
    raise exception 'RENEWAL_REASON_REQUIRED' using errcode='22023';
  end if;
  if p_renewal_status='IN_PROGRESS' and (p_renewal_due_on is null or p_renewal_due_on<current_date) then
    raise exception 'RENEWAL_DUE_DATE_REQUIRED' using errcode='22023';
  end if;
  if p_renewal_owner_user_id is not null and not exists(
    select 1 from public.platform_members pm
    where pm.user_id=p_renewal_owner_user_id and pm.active=true
  ) then
    raise exception 'RENEWAL_OWNER_NOT_ACTIVE' using errcode='22023';
  end if;

  select * into v_before from public.partner_contracts
  where id=p_contract_id for update;
  if not found then raise exception 'CONTRACT_NOT_FOUND' using errcode='P0002'; end if;
  if v_before.status not in ('ACTIVE','SUSPENDED') then
    raise exception 'CONTRACT_NOT_RENEWABLE' using errcode='22023';
  end if;

  perform set_config('app.partner_change_reason',trim(p_renewal_notes),true);
  update public.partner_contracts
  set renewal_status=p_renewal_status,
      renewal_due_on=p_renewal_due_on,
      renewal_owner_user_id=p_renewal_owner_user_id,
      renewal_notes=trim(p_renewal_notes),
      updated_at=now()
  where id=p_contract_id
  returning * into v_after;

  insert into public.partner_operational_audit(
    account_id,entity_type,entity_id,action,actor_user_id,before_state,after_state,reason
  ) values (
    v_after.account_id,'CONTRACT',v_after.id,'CONTRACT_RENEWAL_UPDATED',v_actor,
    jsonb_build_object('renewal_status',v_before.renewal_status,'renewal_due_on',v_before.renewal_due_on,
      'renewal_owner_user_id',v_before.renewal_owner_user_id,'renewal_notes',v_before.renewal_notes),
    jsonb_build_object('renewal_status',v_after.renewal_status,'renewal_due_on',v_after.renewal_due_on,
      'renewal_owner_user_id',v_after.renewal_owner_user_id,'renewal_notes',v_after.renewal_notes),
    trim(p_renewal_notes)
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.current_partner_account_id()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 with eligible as (
  select m.account_id from public.partner_account_members m join public.partner_accounts a on a.id=m.account_id
  join public.profiles p on p.id=m.user_id
  where m.user_id=auth.uid() and auth.uid() is not null and m.active=true
   and a.status='ACTIVE' and p.user_type='parceiro' and p.account_status='ACTIVE'
 )
 select (array_agg(account_id))[1] from eligible having count(*)=1;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_business_and_partner_lifecycle_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_new jsonb:=to_jsonb(new);
  v_old jsonb:=to_jsonb(old);
  v_status text:=v_new->>'status';
  v_old_status text:=v_old->>'status';
  v_recipient uuid;
  v_account uuid;
  v_title text;
  v_body text;
  v_resource text;
  v_entity uuid:=(v_new->>'id')::uuid;
  v_label text;
begin
  if tg_op<>'UPDATE' or v_status is not distinct from v_old_status then return new; end if;
  v_label:=case tg_table_name
    when 'credit_purchase_requests' then 'pedido de compra de créditos'
    when 'platform_service_orders' then 'ordem de serviço'
    when 'service_requests' then 'pedido de serviço'
    when 'partner_ad_campaigns' then 'campanha publicitária'
    when 'partner_ad_payment_orders' then 'cobrança de campanha'
    else 'operação' end;

  if tg_table_name in ('partner_ad_campaigns','partner_ad_payment_orders') then
    v_account:=nullif(v_new->>'account_id','')::uuid;
    v_resource:=case when tg_table_name='partner_ad_campaigns' then 'PARTNER_AD_CAMPAIGN' else 'PARTNER_AD_PAYMENT_ORDER' end;
    select m.user_id into v_recipient from public.partner_account_members m
    join public.partner_accounts a on a.id=m.account_id join public.profiles p on p.id=m.user_id
    where m.account_id=v_account and m.active=true and a.status='ACTIVE'
      and p.account_status='ACTIVE' and p.user_type='parceiro' limit 1;
  else
    v_recipient:=nullif(v_new->>'requester_user_id','')::uuid;
    v_resource:=case tg_table_name when 'credit_purchase_requests' then 'CREDIT_PURCHASE_REQUEST'
      when 'platform_service_orders' then 'PLATFORM_SERVICE_ORDER' else 'SERVICE_REQUEST' end;
  end if;
  if v_recipient is null or v_recipient is not distinct from auth.uid() then return new; end if;

  v_title:=case v_status
    when 'PAID' then 'Pagamento confirmado' when 'COMPLETED' then 'Serviço concluído'
    when 'FAILED' then 'Operação não concluída' when 'REJECTED' then 'Pedido não aprovado'
    when 'CANCELLED' then 'Operação cancelada' when 'PROCESSING' then 'Pedido em processamento'
    when 'APPROVED' then 'Pedido aprovado' when 'ACTIVE' then 'Campanha activada'
    when 'PAUSED' then 'Campanha pausada' when 'ENDED' then 'Campanha terminada'
    when 'REFUNDED' then 'Pagamento reembolsado' else 'Actualização de pedido' end;
  v_body:='O estado do seu '||v_label||' foi actualizado de "'||coalesce(v_old_status,'—')||'" para "'||coalesce(v_status,'—')||'".';

  begin
    insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
    values(v_recipient,'BUSINESS_LIFECYCLE',v_title,v_body,v_resource,v_entity);
  exception when others then
    perform public.record_notification_delivery_failure('business-lifecycle','notify_business_and_partner_lifecycle_change',v_resource,v_entity,SQLSTATE);
  end;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_partner_backoffice_assignment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth', 'pg_temp'
AS $function$
declare
 v_new jsonb:=to_jsonb(new);
 v_old jsonb:=case when tg_op='UPDATE' then to_jsonb(old) else '{}'::jsonb end;
 v_account uuid:=(v_new->>'account_id')::uuid;
 v_entity uuid:=(v_new->>'id')::uuid;
 v_operations uuid:=nullif(v_new->>'assigned_operations_user_id','')::uuid;
 v_commercial uuid:=case when tg_table_name='partner_service_engagements' then nullif(v_new->>'assigned_commercial_user_id','')::uuid else null end;
 v_old_operations uuid:=nullif(v_old->>'assigned_operations_user_id','')::uuid;
 v_old_commercial uuid:=case when tg_table_name='partner_service_engagements' then nullif(v_old->>'assigned_commercial_user_id','')::uuid else null end;
 v_status text:=v_new->>'status';
 v_old_status text:=v_old->>'status';
 v_title text:=coalesce(v_new->>'title','Operação institucional');
 v_partner text;
 v_recipient uuid;
 v_actor uuid:=auth.uid();
 v_status_changed boolean:=tg_op='INSERT' or v_status is distinct from v_old_status;
 v_assignment_changed boolean:=tg_op='INSERT' or v_operations is distinct from v_old_operations or v_commercial is distinct from v_old_commercial;
 v_resource_type text:=case when tg_table_name='partner_ad_campaigns' then 'PARTNER_AD_CAMPAIGN' else 'PARTNER_SERVICE_ENGAGEMENT' end;
begin
 if v_actor is not null and not public.is_super_admin() then raise exception 'FORBIDDEN' using errcode='42501'; end if;
 if not v_status_changed and not v_assignment_changed then return new; end if;
 select name into v_partner from public.partner_accounts where id=v_account;
 for v_recipient in
  select distinct recipient_id
  from unnest(array[v_operations,v_commercial]) as recipients(recipient_id)
  where recipient_id is not null
    and recipient_id is distinct from v_actor
    and exists(select 1 from public.platform_members pm join public.profiles pr on pr.id=pm.user_id
      where pm.user_id=recipient_id and pm.active=true)
 loop
  insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
  values(
   v_recipient,
   'PARTNER_OPERATIONS',
   case when v_status_changed then 'Actualização de operação institucional' else 'Nova responsabilidade institucional' end,
   case when v_status_changed
     then 'A operação "'||left(v_title,120)||'" da entidade "'||left(coalesce(v_partner,'Parceiro'),120)||'" passou para "'||coalesce(v_status,'—')||'".'
     else 'Foi-lhe atribuída responsabilidade na operação "'||left(v_title,120)||'" da entidade "'||left(coalesce(v_partner,'Parceiro'),120)||'". Estado actual: "'||coalesce(v_status,'—')||'".'
   end,
   v_resource_type,v_entity
  );
 end loop;
 return new;
end $function$
;

CREATE OR REPLACE FUNCTION public.partner_relationship_action_history_capture_f365()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or not public.is_super_admin() then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if tg_op = 'INSERT' then
    insert into public.partner_relationship_action_history(action_id,account_id,actor_user_id,event_type,snapshot,note)
    values(new.id,new.account_id,auth.uid(),'CREATED',to_jsonb(new),new.details);
    return new;
  else
    insert into public.partner_relationship_action_history(action_id,account_id,actor_user_id,event_type,snapshot,note)
    values(new.id,new.account_id,auth.uid(),
      case
        when old.status is distinct from new.status then 'STATUS_CHANGED'
        when old.owner_user_id is distinct from new.owner_user_id then 'OWNER_CHANGED'
        when old.due_at is distinct from new.due_at then 'DUE_DATE_CHANGED'
        when old.decision is distinct from new.decision then 'DECISION_CHANGED'
        else 'UPDATED'
      end,to_jsonb(new),coalesce(new.resolution_note,new.details));
    return new;
  end if;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.purchase_promotion_with_credits(p_business_id uuid, p_ad_product_id uuid, p_listing_id uuid, p_title text, p_starts_at timestamp with time zone, p_locations text[] DEFAULT '{}'::text[], p_categories text[] DEFAULT '{}'::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_user uuid := auth.uid();
  v_product public.ad_products;
  v_wallet public.business_credit_wallets;
  v_end timestamptz;
  v_promotion uuid;
  v_factor numeric := 1;
  v_price numeric;
  v_credits integer;
  v_locations text[] := coalesce(p_locations, '{}');
  v_categories text[] := coalesce(p_categories, '{}');
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_business_id is null or p_ad_product_id is null or p_starts_at is null
     or p_starts_at < now() - interval '5 minutes'
     or cardinality(v_locations) > 10 or cardinality(v_categories) > 10
     or exists (select 1 from unnest(v_locations || v_categories) x where length(trim(x)) = 0 or length(x) > 120)
  then raise exception 'INVALID_CAMPAIGN'; end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = p_business_id and b.archived_at is null
      and (b.owner_id = v_user or exists (
        select 1 from public.business_members bm
        where bm.business_id = b.id and bm.user_id = v_user
          and bm.role in ('owner','admin','operator')
      ))
  ) then raise exception 'FORBIDDEN'; end if;

  if p_listing_id is not null and not exists (
    select 1 from public.listings l
    where l.id = p_listing_id and l.business_id = p_business_id
  ) then raise exception 'LISTING_NOT_AVAILABLE'; end if;

  -- Row lock serializes capacity checks for this product, preventing concurrent overselling.
  select * into v_product
  from public.ad_products
  where id = p_ad_product_id and active = true and access_type = 'PAID'
  for update;
  if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;

  if cardinality(v_locations) > 0 then v_factor := v_factor + 0.10; end if;
  if cardinality(v_categories) > 0 then v_factor := v_factor + 0.10; end if;
  v_price := round(v_product.direct_price_mzn * v_factor, 2);
  v_credits := ceil(v_product.credit_price * v_factor);
  v_end := p_starts_at + make_interval(days => v_product.duration_days);

  if (
    select count(*) from public.business_promotions bp
    where bp.ad_product_id = v_product.id
      and bp.status in ('PENDING','ACTIVE')
      and bp.starts_at < v_end and bp.ends_at > p_starts_at
  ) >= v_product.capacity then raise exception 'NO_AVAILABILITY'; end if;

  select * into v_wallet
  from public.business_credit_wallets
  where business_id = p_business_id
  for update;
  if not found then
    insert into public.business_credit_wallets(business_id,balance_credits)
    values (p_business_id,0) returning * into v_wallet;
  end if;
  if v_wallet.balance_credits < v_credits then raise exception 'INSUFFICIENT_CREDITS'; end if;

  update public.business_credit_wallets
  set balance_credits = balance_credits - v_credits, updated_at = now()
  where id = v_wallet.id;

  insert into public.business_promotions(
    business_id,listing_id,title,placement,status,starts_at,ends_at,budget,currency,
    ad_product_id,payment_method,price_mzn,credits_charged,audience_mode
  ) values (
    p_business_id,p_listing_id,coalesce(nullif(trim(p_title),''),v_product.name),
    v_product.placement,case when p_starts_at<=now() then 'ACTIVE' else 'PENDING' end,p_starts_at,v_end,v_price,'MZN',
    v_product.id,'CREDITS',v_price,v_credits,
    case when cardinality(v_locations)+cardinality(v_categories)>0 then 'TARGETED' else 'GENERAL' end
  ) returning id into v_promotion;

  insert into public.credit_transactions(
    wallet_id,type,credits,amount_mzn,reference_type,reference_id,description
  ) values (
    v_wallet.id,'CONSUMPTION',-v_credits,v_price,'BUSINESS_PROMOTION',v_promotion,
    'Publicidade: ' || v_product.name ||
      case when cardinality(v_locations)+cardinality(v_categories)>0 then ' · visibilidade direccionada' else '' end
  );

  insert into public.business_promotion_targets(promotion_id,target_type,target_value)
  select v_promotion,'LOCATION',trim(x) from unnest(v_locations) x where trim(x)<>'';
  insert into public.business_promotion_targets(promotion_id,target_type,target_value)
  select v_promotion,'CATEGORY',trim(x) from unnest(v_categories) x where trim(x)<>'';

  return jsonb_build_object(
    'promotion_id',v_promotion,'credits_charged',v_credits,
    'price_mzn',v_price,'ends_at',v_end
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.request_promotion_with_mpesa(p_business_id uuid, p_ad_product_id uuid, p_listing_id uuid, p_title text, p_starts_at timestamp with time zone, p_locations text[] DEFAULT '{}'::text[], p_categories text[] DEFAULT '{}'::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_user uuid := auth.uid();
  v_product public.ad_products;
  v_end timestamptz;
  v_promotion uuid;
  v_factor numeric := 1;
  v_price numeric;
  v_locations text[] := coalesce(p_locations, '{}');
  v_categories text[] := coalesce(p_categories, '{}');
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = p_business_id and b.archived_at is null
  ) then raise exception 'BUSINESS_NOT_AVAILABLE'; end if;

  if not exists (
    select 1 from public.businesses b
    where b.id = p_business_id
      and b.archived_at is null
      and b.owner_id = v_user
  ) and not exists (
    select 1 from public.business_members bm
    where bm.business_id = p_business_id
      and bm.user_id = v_user
      and bm.role in ('owner', 'admin', 'operator')
  ) then
    raise exception 'FORBIDDEN';
  end if;

  if p_starts_at is null or p_starts_at < now() then
    raise exception 'INVALID_CAMPAIGN_DATES';
  end if;
  if length(trim(coalesce(p_title, ''))) > 160 then
    raise exception 'INVALID_CAMPAIGN_TITLE';
  end if;
  if cardinality(v_locations) > 10 or cardinality(v_categories) > 10
     or exists (select 1 from unnest(v_locations || v_categories) x where length(trim(x)) = 0 or length(trim(x)) > 120) then
    raise exception 'INVALID_CAMPAIGN_TARGETS';
  end if;

  -- FOR UPDATE serializes paid and credit-backed reservations for this product.
  select * into v_product
  from public.ad_products
  where id = p_ad_product_id and active = true and access_type = 'PAID'
  for update;
  if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;
  if v_product.direct_price_mzn is null or v_product.direct_price_mzn<=0 then
    raise exception 'INVALID_PRODUCT_PRICE';
  end if;

  if p_listing_id is not null and not exists (
    select 1 from public.listings l
    where l.id = p_listing_id and l.business_id = p_business_id and l.status = 'PUBLISHED'
  ) then
    raise exception 'LISTING_NOT_AVAILABLE';
  end if;

  if cardinality(v_locations) > 0 then v_factor := v_factor + 0.10; end if;
  if cardinality(v_categories) > 0 then v_factor := v_factor + 0.10; end if;
  v_price := round(v_product.direct_price_mzn * v_factor, 2);
  v_end := p_starts_at + make_interval(days => v_product.duration_days);

  if (
    select count(*) from public.business_promotions bp
    where bp.ad_product_id = v_product.id
      and bp.status in ('PENDING', 'ACTIVE', 'PAUSED')
      and bp.starts_at < v_end and bp.ends_at > p_starts_at
  ) >= v_product.capacity then
    raise exception 'NO_AVAILABILITY';
  end if;

  insert into public.business_promotions(
    business_id, listing_id, title, placement, slot, status, starts_at, ends_at,
    budget, currency, ad_product_id, payment_method, price_mzn, audience_mode
  ) values (
    p_business_id, p_listing_id, coalesce(nullif(trim(p_title), ''), v_product.name),
    v_product.placement, v_product.slot, 'PENDING', p_starts_at, v_end, v_price, 'MZN',
    v_product.id, 'MPESA', v_price,
    case when cardinality(v_locations) + cardinality(v_categories) > 0 then 'TARGETED' else 'GENERAL' end
  ) returning id into v_promotion;

  insert into public.business_promotion_targets(promotion_id, target_type, target_value)
  select v_promotion, 'LOCATION', trim(x) from unnest(v_locations) x;
  insert into public.business_promotion_targets(promotion_id, target_type, target_value)
  select v_promotion, 'CATEGORY', trim(x) from unnest(v_categories) x;

  return jsonb_build_object('promotion_id', v_promotion, 'price_mzn', v_price, 'ends_at', v_end);
end;
$function$
;

-- Same access as in the rebuilt release, also where a function was missing.
revoke all on function private.admin_save_mpesa_gateway_config_internal(jsonb,text,text) from public,anon,authenticated,service_role;
revoke all on function public.admin_cancel_partner_ad_campaign(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.admin_cancel_partner_ad_campaign(uuid,text,text) to authenticated,service_role;
revoke all on function public.admin_confirm_partner_bank_transfer(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.admin_confirm_partner_bank_transfer(uuid,text) to authenticated,service_role;
revoke all on function public.admin_create_partner_ad_campaign_bank_transfer(uuid,uuid,uuid,text,text,timestamp with time zone,timestamp with time zone,numeric,uuid) from public,anon,authenticated,service_role;
grant execute on function public.admin_create_partner_ad_campaign_bank_transfer(uuid,uuid,uuid,text,text,timestamp with time zone,timestamp with time zone,numeric,uuid) to authenticated,service_role;
revoke all on function public.admin_get_mpesa_gateway_config() from public,anon,authenticated,service_role;
grant execute on function public.admin_get_mpesa_gateway_config() to authenticated,service_role;
revoke all on function public.admin_issue_partner_invoice(uuid,uuid,uuid,uuid,text,numeric) from public,anon,authenticated,service_role;
grant execute on function public.admin_issue_partner_invoice(uuid,uuid,uuid,uuid,text,numeric) to authenticated,service_role;
revoke all on function public.admin_partner_execution_renewal_dashboard_f362() from public,anon,authenticated,service_role;
grant execute on function public.admin_partner_execution_renewal_dashboard_f362() to authenticated,service_role;
revoke all on function public.admin_partner_relationship_action_dashboard_f365() from public,anon,authenticated,service_role;
grant execute on function public.admin_partner_relationship_action_dashboard_f365() to authenticated,service_role;
revoke all on function public.admin_partner_relationship_performance_f364() from public,anon,authenticated,service_role;
grant execute on function public.admin_partner_relationship_performance_f364() to authenticated,service_role;
revoke all on function public.admin_record_partner_bank_transfer(uuid,numeric,text,text,text,date,text,uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.admin_record_partner_bank_transfer(uuid,numeric,text,text,text,date,text,uuid,uuid,uuid,uuid) to authenticated,service_role;
revoke all on function public.admin_save_mpesa_gateway_config(jsonb,text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.admin_save_mpesa_gateway_config(jsonb,text,text,text) to authenticated,service_role;
revoke all on function public.admin_transition_partner_ad_campaign(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.admin_transition_partner_ad_campaign(uuid,text,text) to authenticated,service_role;
revoke all on function public.admin_update_partner_contract_renewal_f363(uuid,text,date,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.admin_update_partner_contract_renewal_f363(uuid,text,date,uuid,text) to authenticated,service_role;
revoke all on function public.current_partner_account_id() from public,anon,authenticated,service_role;
grant execute on function public.current_partner_account_id() to authenticated,service_role;
revoke all on function public.notify_business_and_partner_lifecycle_change() from public,anon,authenticated,service_role;
grant execute on function public.notify_business_and_partner_lifecycle_change() to service_role;
revoke all on function public.notify_partner_backoffice_assignment() from public,anon,authenticated,service_role;
grant execute on function public.notify_partner_backoffice_assignment() to service_role;
revoke all on function public.partner_relationship_action_history_capture_f365() from public,anon,authenticated,service_role;
grant execute on function public.partner_relationship_action_history_capture_f365() to service_role;
revoke all on function public.purchase_promotion_with_credits(uuid,uuid,uuid,text,timestamp with time zone,text[],text[]) from public,anon,authenticated,service_role;
grant execute on function public.purchase_promotion_with_credits(uuid,uuid,uuid,text,timestamp with time zone,text[],text[]) to authenticated,service_role;
revoke all on function public.request_promotion_with_mpesa(uuid,uuid,uuid,text,timestamp with time zone,text[],text[]) from public,anon,authenticated,service_role;
grant execute on function public.request_promotion_with_mpesa(uuid,uuid,uuid,text,timestamp with time zone,text[],text[]) to authenticated,service_role;
