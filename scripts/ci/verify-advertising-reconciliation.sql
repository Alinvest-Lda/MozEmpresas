-- Verify schema reconciliation, Super Admin guards, lifecycle, audit and evidence immutability.
do $verify$
declare
  v_admin uuid:='90000000-0000-0000-0000-000000000099';
  v_promotion uuid:='20000000-0000-0000-0000-000000000001';
  v_business uuid:='20000000-0000-4000-8000-000000000001';
  v_request uuid:='30000000-0000-0000-0000-000000000001';
  v_partner uuid:='40000000-0000-0000-0000-000000000001';
  v_expiry timestamptz;
  v_count bigint;
  v_impressions bigint;
  v_clicks bigint;
begin
  insert into auth.users(id) values(v_admin);
  insert into public.platform_members(user_id,role,active) values(v_admin,'super_admin',true);
  perform set_config('request.jwt.claim.sub',v_admin::text,true);

  if not exists(select 1 from information_schema.columns where table_schema='public' and table_name='business_promotions' and column_name='paid_at')
     or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='business_promotions' and column_name='payment_reference') then
    raise exception 'BUSINESS_PROMOTION_SETTLEMENT_COLUMNS_MISSING';
  end if;
  if not exists(select 1 from information_schema.columns where table_schema='public' and table_name='partner_ad_campaign_status_events' and column_name='action_reason') then
    raise exception 'PARTNER_CAMPAIGN_REASON_COLUMN_MISSING';
  end if;
  if to_regprocedure('public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric)') is null
     or to_regprocedure('public.admin_transition_partner_ad_campaign(uuid,text,text)') is null
     or to_regprocedure('public.admin_advertising_delivery_metrics_f377(uuid[],uuid[])') is null then
    raise exception 'ADVERTISING_RECONCILIATION_RPC_MISSING';
  end if;

  insert into public.business_promotions(
    id,business_id,title,placement,status,starts_at,ends_at,budget,currency,ad_product_id,
    payment_method,price_mzn,audience_mode,paid_at,payment_reference
  ) values(
    v_promotion,v_business,'Campaign test','DIRECTORY','PENDING',now()-interval '1 minute',
    now()+interval '1 day',500,'MZN','60000000-0000-4000-8000-000000000001',
    'MPESA',500,'GENERAL',now(),'MPESA-TEST-0001'
  );
  perform public.admin_update_advertising_status('BUSINESS_PROMOTION',v_promotion,'ACTIVE','Activação após confirmação de pagamento');
  select count(*) into v_count from public.advertising_admin_events
  where entity_type='BUSINESS_PROMOTION' and entity_id=v_promotion and new_status='ACTIVE';
  if v_count<>1 then raise exception 'BUSINESS_PROMOTION_AUDIT_MISSING'; end if;

  begin
    update public.business_promotions set payment_reference='MPESA-ALTERED-0002' where id=v_promotion;
    raise exception 'BUSINESS_PROMOTION_EVIDENCE_MUTATION_NOT_BLOCKED';
  exception when check_violation then
    if sqlerrm not like '%BUSINESS_PROMOTION_SETTLEMENT_EVIDENCE_IMMUTABLE%' then raise; end if;
  end;

  insert into public.advertising_requests(id,status,bank_transfer_expires_at)
  values(v_request,'AWAITING_PAYMENT',now()-interval '1 minute');

  -- The full application flow must reject an authenticated non-admin before
  -- changing payment state or writing settlement evidence.
  insert into auth.users(id) values('90000000-0000-0000-0000-000000000098');
  perform set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000098',true);
  begin
    perform public.admin_update_advertising_status('ADVERTISING_REQUEST',v_request,'PAID',
      'Tentativa sem privilégio','MPESA','MPESA-UNAUTH-0001',1500);
    raise exception 'NON_ADMIN_ADVERTISING_STATUS_CHANGE_WAS_ALLOWED';
  exception when insufficient_privilege then
    if sqlerrm <> 'FORBIDDEN' then raise; end if;
  end;
  if (select status from public.advertising_requests where id=v_request) <> 'AWAITING_PAYMENT'
     or (select payment_reference from public.advertising_requests where id=v_request) is not null then
    raise exception 'NON_ADMIN_ADVERTISING_ATTEMPT_MUTATED_PAYMENT_STATE';
  end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);

  begin
    perform public.admin_update_advertising_status('ADVERTISING_REQUEST',v_request,'PAID','Confirmação de transferência bancária','BANK_TRANSFER','BANK-TEST-0001',1500);
    raise exception 'EXPIRED_BANK_TRANSFER_ACCEPTED';
  exception when check_violation then
    if sqlerrm not like '%BANK_TRANSFER_CONFIRMATION_EXPIRED%' then raise; end if;
  end;

  perform public.admin_update_advertising_status('ADVERTISING_REQUEST',v_request,'AWAITING_PAYMENT','Renovação do prazo de pagamento');
  select bank_transfer_expires_at into v_expiry from public.advertising_requests where id=v_request;
  if v_expiry < now()+interval '23 hours 59 minutes' then raise exception 'BANK_TRANSFER_DEADLINE_NOT_RENEWED'; end if;
  select count(*) into v_count from public.advertising_admin_events
  where entity_type='ADVERTISING_REQUEST' and entity_id=v_request and old_status='AWAITING_PAYMENT' and new_status='AWAITING_PAYMENT';
  if v_count<>1 then raise exception 'BANK_TRANSFER_RENEWAL_AUDIT_MISSING'; end if;

  perform public.admin_update_advertising_status('ADVERTISING_REQUEST',v_request,'PAID','Pagamento M-Pesa validado','MPESA','MPESA-TEST-0002',1500);
  begin
    update public.advertising_requests set payment_reference='MPESA-ALTERED-0003' where id=v_request;
    raise exception 'ADVERTISING_REQUEST_EVIDENCE_MUTATION_NOT_BLOCKED';
  exception when check_violation then
    if sqlerrm not like '%ADVERTISING_SETTLEMENT_EVIDENCE_IMMUTABLE%' then raise; end if;
  end;

  insert into public.partner_ad_campaigns(id,account_id,status)
  values(v_partner,v_admin,'REQUESTED');
  perform set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000098',true);
  begin
    perform public.admin_transition_partner_ad_campaign(v_partner,'APPROVED','Tentativa sem privilégio');
    raise exception 'NON_ADMIN_PARTNER_CAMPAIGN_TRANSITION_WAS_ALLOWED';
  exception when insufficient_privilege then
    if sqlerrm <> 'FORBIDDEN' then raise; end if;
  end;
  if (select status from public.partner_ad_campaigns where id=v_partner) <> 'REQUESTED' then
    raise exception 'NON_ADMIN_PARTNER_CAMPAIGN_ATTEMPT_MUTATED_STATUS';
  end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  perform public.admin_transition_partner_ad_campaign(v_partner,'APPROVED','Aprovação após validação interna');
  select count(*) into v_count from public.partner_ad_campaign_status_events
  where campaign_id=v_partner and new_status='APPROVED'
    and action_reason='Aprovação após validação interna';
  if v_count<>1 then raise exception 'PARTNER_CAMPAIGN_REASON_AUDIT_MISSING'; end if;

  insert into public.ad_delivery_events(campaign_source,campaign_id,event_type)
  values('partner',v_partner,'IMPRESSION'),('partner',v_partner,'CLICK');
  select impressions_count,clicks_count into v_impressions,v_clicks
  from public.admin_advertising_delivery_metrics_f377('{}'::uuid[],array[v_partner]);
  if v_impressions<>1 or v_clicks<>1 then raise exception 'ADVERTISING_DELIVERY_METRICS_FAILED'; end if;

  perform set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000098',true);
  begin
    perform * from public.admin_advertising_delivery_metrics_f377('{}'::uuid[],array[v_partner]);
    raise exception 'NON_ADMIN_ADVERTISING_METRICS_READ_WAS_ALLOWED';
  exception when insufficient_privilege then
    if sqlerrm <> 'FORBIDDEN' then raise; end if;
  end;
end;
$verify$;
