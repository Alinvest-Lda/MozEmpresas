-- Renewals, documents, notices, email queue and second step on the released schema.
\set ON_ERROR_STOP on
begin;
do $check$
declare
  owner_id uuid:=gen_random_uuid(); staff_id uuid:=gen_random_uuid(); staff2_id uuid:=gen_random_uuid(); other_id uuid:=gen_random_uuid();
  business uuid; service uuid; first_order uuid; second_order uuid; third_order uuid; sub public.platform_service_subscriptions%rowtype;
  first_end timestamptz; doc public.financial_documents%rowtype; promotion uuid; request uuid; package uuid; n integer; claimed record; result jsonb;
  claims text;
begin
  insert into auth.users(id,email) values(owner_id,'dona@verify.test'),(staff_id,'super@verify.test'),(staff2_id,'gestora@verify.test'),(other_id,'outra@verify.test');
  insert into public.profiles(id,full_name) select id,email from auth.users where id in (owner_id,staff_id,staff2_id,other_id) on conflict(id) do nothing;
  insert into public.platform_members(user_id,role,active) values(staff_id,'super_admin',true),(staff2_id,'commercial_manager',true);
  insert into public.businesses(owner_id,name,slug,is_public) values(owner_id,'Renovações, Lda.','renovacoes-verify',true) returning id into business;
  insert into public.business_credit_wallets(business_id,balance_credits) values(business,1000) on conflict(business_id) do update set balance_credits=1000;
  insert into public.platform_services(slug,name,description,category,price,billing,renewal_period) values('mensal-verify','Serviço mensal','x','Presença',100,'MONTHLY','MONTHLY') returning id into service;

  -- The company fills in its billing details; someone else cannot.
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'role','authenticated','aal','aal1')::text,true);
  set local role authenticated;
  insert into public.business_billing_profiles(business_id,legal_name,nuit) values(business,'Renovações Limitada','400123456');
  reset role;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',other_id,'role','authenticated','aal','aal1')::text,true);
  set local role authenticated;
  begin
    update public.business_billing_profiles set nuit='999999999' where business_id=business;
    get diagnostics n=row_count; if n<>0 then raise exception 'BILLING_OPEN_TO_STRANGERS'; end if;
  end;
  if exists(select 1 from public.business_billing_profiles) then raise exception 'BILLING_READ_BY_STRANGERS'; end if;
  reset role;

  -- Buying again while the service runs extends it.
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'role','authenticated','aal','aal1')::text,true);
  first_order:=public.purchase_platform_service_with_credits(service,business,owner_id,gen_random_uuid());
  select * into strict sub from public.platform_service_subscriptions where business_id=business;
  first_end:=sub.ends_at;
  second_order:=public.purchase_platform_service_with_credits(service,business,owner_id,gen_random_uuid());
  third_order:=public.purchase_platform_service_with_credits(service,business,owner_id,gen_random_uuid());
  select * into strict sub from public.platform_service_subscriptions where business_id=business;
  if sub.ends_at<>first_end+interval '1 month'+interval '1 month' or sub.current_order_id<>third_order then raise exception 'RENEWAL_DATES_WRONG: %',sub.ends_at; end if;
  if (select renewed_from_order_id from public.platform_service_orders where id=second_order) is distinct from first_order then raise exception 'RENEWAL_LINK_MISSING'; end if;
  select * into strict doc from public.financial_documents where reference_id=second_order;
  if doc.metadata#>>'{customer,nuit}'<>'400123456' or doc.metadata->>'description'<>'Serviço mensal' or (doc.metadata->>'period_start')::timestamptz<>first_end then
    raise exception 'DOCUMENT_SNAPSHOT_WRONG: %',doc.metadata; end if;

  -- Refunding the middle period keeps the others.
  perform set_config('request.jwt.claims',jsonb_build_object('sub',staff_id,'role','authenticated','aal','aal2')::text,true);
  perform public.admin_cancel_platform_service_order(second_order,'Anulação do segundo período');
  select * into strict sub from public.platform_service_subscriptions where business_id=business;
  if sub.status<>'ACTIVE' or sub.ends_at>first_end+interval '32 days' or sub.ends_at<first_end+interval '27 days' then raise exception 'MIDDLE_REFUND_WRONG: %',sub.ends_at; end if;
  if (select renewed_from_order_id from public.platform_service_orders where id=third_order) is distinct from first_order then raise exception 'MIDDLE_REFUND_LINK_WRONG'; end if;
  -- Refunding the last one returns to the first period.
  perform public.admin_cancel_platform_service_order(third_order,'Anulação do último período');
  select * into strict sub from public.platform_service_subscriptions where business_id=business;
  if sub.status<>'ACTIVE' or sub.ends_at<>first_end or sub.current_order_id<>first_order then raise exception 'LAST_REFUND_WRONG'; end if;
  if (select count(*) from public.admin_service_subscriptions(10) where business_id=business and amount_mzn=100)<>1 then raise exception 'ADMIN_RECURRING_WRONG'; end if;

  -- The configured percentage is added to money prices only, and only a Super Admin sets it.
  perform set_config('request.jwt.claims',jsonb_build_object('sub',staff2_id,'role','authenticated','aal','aal2')::text,true);
  set local role authenticated;
  begin insert into public.platform_billing_settings(legal_name,nuit,price_surcharge_percent,updated_by) values('Outra','400000000',30,staff2_id); raise exception 'SURCHARGE_OPEN';
  exception when insufficient_privilege then null; end;
  reset role;
  insert into public.platform_billing_settings(legal_name,nuit,price_surcharge_percent) values('Emissor, Lda','400000000',2.5) on conflict(id) do update set price_surcharge_percent=2.5;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'role','authenticated','aal','aal1')::text,true);
  if public.price_with_surcharge(333.33)<>341.66 then raise exception 'SURCHARGE_ROUNDING'; end if;
  result:=public.create_mpesa_platform_service_order(service,business,owner_id,gen_random_uuid());
  if (select o.amount_mzn from public.platform_service_orders o where o.id=(result->>'order_id')::uuid)<>102.50
    or (select p.amount_mzn from public.financial_payments p where p.id=(result->>'payment_id')::uuid)<>102.50 then raise exception 'SURCHARGE_NOT_CHARGED'; end if;
  insert into public.credit_packages(code,name,credit_volume,price_mzn) values('VERIFY-TAXA','Pacote',50,500) returning id into package;
  set local role authenticated;
  begin insert into public.credit_purchase_requests(business_id,package_id,requester_user_id,status,amount_mzn,credits,payment_method,payment_reference)
    values(business,package,owner_id,'PAYMENT_PENDING',500,50,'MPESA','MEAAAAAAAAAAA1'); raise exception 'CREDITS_WITHOUT_SURCHARGE';
  exception when insufficient_privilege then null; end;
  insert into public.credit_purchase_requests(business_id,package_id,requester_user_id,status,amount_mzn,credits,payment_method,payment_reference)
    values(business,package,owner_id,'PAYMENT_PENDING',512.50,50,'MPESA','MEAAAAAAAAAAA1');
  reset role;
  update public.credit_purchase_requests set status='CANCELLED' where payment_reference='MEAAAAAAAAAAA1';
  if (select amount_mzn from public.platform_service_orders where id=public.purchase_platform_service_with_credits(service,business,owner_id,gen_random_uuid()))<>100 then raise exception 'SURCHARGE_CHARGED_TWICE'; end if;
  update public.platform_service_subscriptions set status='CANCELLED' where business_id=business and id<>sub.id;
  select * into strict sub from public.platform_service_subscriptions where id=sub.id;

  -- Notices: once per threshold, then expiry.
  delete from public.notifications where user_id=owner_id;
  update public.platform_service_subscriptions set starts_at=now()-interval '24 days',ends_at=now()+interval '6 days' where id=sub.id;
  perform public.process_commercial_deadlines(); perform public.process_commercial_deadlines();
  select count(*) into n from public.notifications where user_id=owner_id and type='COMMERCIAL_DEADLINE'; if n<>1 then raise exception 'NOTICE_COUNT_7: %',n; end if;
  update public.platform_service_subscriptions set starts_at=now()-interval '2 months',ends_at=now()-interval '1 minute' where id=sub.id;
  perform public.process_commercial_deadlines(); perform public.process_commercial_deadlines();
  select count(*) into n from public.notifications where user_id=owner_id and type='COMMERCIAL_DEADLINE'; if n<>2 then raise exception 'NOTICE_COUNT_EXPIRED: %',n; end if;
  if (select status from public.platform_service_subscriptions where id=sub.id)<>'EXPIRED' then raise exception 'SUBSCRIPTION_NOT_EXPIRED'; end if;

  -- Settled credits and campaigns leave one document each.
  insert into public.credit_packages(code,name,credit_volume,price_mzn) values('VERIFY','Pacote',50,500) returning id into package;
  insert into public.credit_purchase_requests(business_id,package_id,requester_user_id,status,amount_mzn,credits,payment_method,payment_reference)
    values(business,package,owner_id,'PAYMENT_PENDING',500,50,'MPESA','VERIFYREF1') returning id into request;
  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  perform public.confirm_mpesa_credit_purchase('VERIFYREF1','TX-VERIFY-1',500,'MZN'); perform public.confirm_mpesa_credit_purchase('VERIFYREF1','TX-VERIFY-1',500,'MZN');
  select * into strict doc from public.financial_documents where reference_id=request;
  if doc.status<>'PAID' or doc.amount_mzn<>500 or doc.metadata#>>'{customer,name}'<>'Renovações Limitada' then raise exception 'CREDIT_DOCUMENT_WRONG'; end if;
  insert into public.business_promotions(business_id,title,placement,status,payment_method,price_mzn,starts_at,ends_at)
    values(business,'Campanha','HOME','PENDING','MPESA',300,now()+interval '3 days',now()+interval '10 days') returning id into promotion;
  update public.business_promotions set paid_at=now(),payment_reference='ADREF' where id=promotion;
  if (select status from public.financial_documents where reference_id=promotion)<>'PAID' then raise exception 'AD_DOCUMENT_MISSING'; end if;
  update public.business_promotions set status='CANCELLED' where id=promotion;
  if (select status from public.financial_documents where reference_id=promotion)<>'VOID' then raise exception 'AD_DOCUMENT_NOT_VOIDED'; end if;

  -- Email queue: leased once, retried after a failure, respects the preference.
  delete from public.notification_emails;
  insert into public.notification_preferences(user_id,email_enabled) values(other_id,false);
  insert into public.notifications(user_id,type,title,body) values(owner_id,'PAYMENT','Pagamento','x'),(owner_id,'SAVED_SEARCH_MATCH','Pesquisa','x'),(other_id,'PAYMENT','Pagamento','x'),(other_id,'ACCOUNT_GOVERNANCE','Conta','x');
  select count(*) into n from public.claim_notification_emails(10); if n<>2 then raise exception 'EMAIL_QUEUE_SIZE: %',n; end if;
  select count(*) into n from public.claim_notification_emails(10); if n<>0 then raise exception 'EMAIL_LEASED_TWICE'; end if;
  select e.notification_id into claimed from public.notification_emails e join public.notifications t on t.id=e.notification_id where t.user_id=owner_id;
  perform public.finish_notification_email(claimed.notification_id,false,'DELIVERY_FAILED');
  if (select status from public.notification_emails where notification_id=claimed.notification_id)<>'PENDING' then raise exception 'EMAIL_NOT_RETRIED'; end if;
  perform public.finish_notification_email(claimed.notification_id,true);
  if (select status from public.notification_emails where notification_id=claimed.notification_id)<>'PENDING' then raise exception 'EMAIL_FINISHED_WITHOUT_LEASE'; end if;
  if public.dispatch_notification_emails() then raise exception 'DISPATCH_WITHOUT_CONFIGURATION'; end if;

  -- Second step: with a verified factor, the password alone has no identity.
  insert into auth.mfa_factors(id,user_id,friendly_name,factor_type,status,created_at,updated_at,secret) values(gen_random_uuid(),staff_id,'t','totp','verified',now(),now(),'JBSWY3DPEHPK3PXP');
  perform set_config('request.jwt.claims',jsonb_build_object('sub',staff_id,'role','authenticated','aal','aal1')::text,true);
  if public.second_factor_satisfied() then raise exception 'SECOND_FACTOR_NOT_REQUIRED'; end if;
  perform public.enforce_second_factor();
  if auth.uid() is not null or public.is_super_admin() or public.has_platform_permission('commercial.manage') then raise exception 'SECOND_FACTOR_BYPASSED'; end if;
  claims:=jsonb_build_object('sub',staff_id,'role','authenticated','aal','aal2')::text;
  perform set_config('request.jwt.claims',claims,true); perform public.enforce_second_factor();
  if not public.is_super_admin() then raise exception 'SECOND_FACTOR_BLOCKS_COMPLETED_SESSION'; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',other_id,'role','authenticated','aal','aal1')::text,true); perform public.enforce_second_factor();
  if auth.uid() is null then raise exception 'SECOND_FACTOR_BLOCKS_CUSTOMERS'; end if;
  perform set_config('request.jwt.claims','{"role":"anon"}',true); perform public.enforce_second_factor();

  -- Only a Super Admin removes someone else's second step, with a reason.
  insert into auth.mfa_factors(id,user_id,friendly_name,factor_type,status,created_at,updated_at,secret) values(gen_random_uuid(),staff2_id,'t','totp','verified',now(),now(),'JBSWY3DPEHPK3PXP');
  perform set_config('request.jwt.claims',jsonb_build_object('sub',staff2_id,'role','authenticated','aal','aal2')::text,true);
  begin perform public.admin_authorize_second_factor_reset(staff_id,'Tentativa sem permissão'); raise exception 'RESET_OPEN'; exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claims',claims,true);
  begin perform public.admin_authorize_second_factor_reset(staff_id,'A própria conta'); raise exception 'SELF_RESET_OPEN'; exception when insufficient_privilege then null; end;
  perform public.admin_authorize_second_factor_reset(staff2_id,'Perdeu o telemóvel');
  if not exists(select 1 from public.account_admin_audit_log where target_user_id=staff2_id and action='ADMIN_SECOND_FACTOR_RESET' and actor_user_id=staff_id) then raise exception 'RESET_NOT_AUDITED'; end if;
  perform public.admin_record_password_recovery(staff2_id);
  raise notice 'RENEWALS_DOCUMENTS_SECOND_FACTOR_OK';
end $check$;
rollback;
