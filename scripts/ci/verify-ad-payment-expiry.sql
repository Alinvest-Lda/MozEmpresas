-- Exercise the actual F392 trigger and F412 reconciler using isolated synthetic records only.
do $test$
declare
  v_account uuid:='10000000-0000-4000-8000-000000000001';
  v_user uuid:='20000000-0000-4000-8000-000000000001';
  v_expired_campaign uuid:='30000000-0000-4000-8000-000000000001';
  v_live_campaign uuid:='30000000-0000-4000-8000-000000000002';
  v_expired_doc uuid:='40000000-0000-4000-8000-000000000001';
  v_live_doc uuid:='40000000-0000-4000-8000-000000000002';
  v_expired_payment uuid:='50000000-0000-4000-8000-000000000001';
  v_live_payment uuid:='50000000-0000-4000-8000-000000000002';
  v_result jsonb;
  v_failed boolean:=false;
begin
  insert into public.partner_ad_campaigns(id,title,account_id,price_mzn,status)
  values(v_expired_campaign,'Expired campaign',v_account,1200,'REQUESTED'),
        (v_live_campaign,'Live pending campaign',v_account,1300,'REQUESTED');
  insert into public.partner_account_members(account_id,user_id,active) values(v_account,v_user,true);
  insert into public.platform_members(user_id,active,role) values(v_user,true,'super_admin');
  insert into public.financial_documents(id,amount_mzn,status,partner_account_id)
  values(v_expired_doc,1200,'ISSUED',v_account),(v_live_doc,1300,'ISSUED',v_account);

  insert into public.financial_payments(
    id,partner_account_id,user_id,campaign_id,amount_mzn,currency,method,status,document_id,created_at
  ) values
    (v_expired_payment,v_account,v_user,v_expired_campaign,1200,'MZN','BANK_TRANSFER','PENDING',v_expired_doc,now()-interval '25 hours'),
    (v_live_payment,v_account,v_user,v_live_campaign,1300,'MZN','BANK_TRANSFER','PENDING',v_live_doc,now()-interval '1 hour');

  if (select expires_at from public.financial_payments where id=v_expired_payment) > now() then
    raise exception 'F392 expired payment received future expiry';
  end if;
  if (select expires_at from public.financial_payments where id=v_live_payment) <= now() then
    raise exception 'F392 active payment received expired deadline';
  end if;

  insert into public.partner_ad_payment_orders(
    id,campaign_id,payment_method,status,financial_payment_id,amount_mzn,financial_document_id,account_id
  ) values
    ('60000000-0000-4000-8000-000000000001',v_expired_campaign,'BANK_TRANSFER','PENDING',v_expired_payment,1200,v_expired_doc,v_account),
    ('60000000-0000-4000-8000-000000000002',v_live_campaign,'BANK_TRANSFER','PENDING',v_live_payment,1300,v_live_doc,v_account);

  v_result:=public.reconcile_advertising_and_bank_transfer_expiry_f412();
  if (v_result#>>'{bank_transfers,payments_expired}')::int<>1 then
    raise exception 'F412 expected one expired payment, got %',v_result;
  end if;
  if (select status from public.financial_payments where id=v_expired_payment)<>'FAILED' then
    raise exception 'F412 did not fail expired payment';
  end if;
  if (select status from public.partner_ad_payment_orders where financial_payment_id=v_expired_payment)<>'FAILED' then
    raise exception 'F412 did not fail linked order';
  end if;
  if (select status from public.financial_documents where id=v_expired_doc)<>'VOID' then
    raise exception 'F412 did not void issued document';
  end if;
  if (select status from public.financial_payments where id=v_live_payment)<>'PENDING' then
    raise exception 'F412 incorrectly expired unexpired payment';
  end if;
  if (select status from public.partner_ad_payment_orders where financial_payment_id=v_live_payment)<>'PENDING' then
    raise exception 'F412 incorrectly failed unexpired order';
  end if;
  if (select status from public.financial_documents where id=v_live_doc)<>'ISSUED' then
    raise exception 'F412 incorrectly voided unexpired document';
  end if;

  v_result:=public.reconcile_advertising_and_bank_transfer_expiry_f412();
  if (v_result#>>'{bank_transfers,payments_expired}')::int<>0 then
    raise exception 'F412 reconciliation is not idempotent: %',v_result;
  end if;

  perform set_config('request.jwt.claim.sub',v_user::text,true);
  perform public.admin_confirm_partner_bank_transfer(v_live_payment,'CI bank transfer settlement');
  if (select status from public.financial_payments where id=v_live_payment)<>'CONFIRMED' then
    raise exception 'F392 bank transfer confirmation did not settle payment';
  end if;
  if (select expires_at from public.financial_payments where id=v_live_payment) is not null then
    raise exception 'F392 did not clear expiry after settlement';
  end if;
  if (select status from public.partner_ad_payment_orders where financial_payment_id=v_live_payment)<>'PAID' then
    raise exception 'F392 bank transfer confirmation did not settle order';
  end if;
  if (select status from public.financial_documents where id=v_live_doc)<>'PAID' then
    raise exception 'F392 bank transfer confirmation did not settle document';
  end if;
  if (select status from public.partner_ad_campaigns where id=v_live_campaign)<>'APPROVED' then
    raise exception 'F392 bank transfer confirmation did not approve campaign';
  end if;
  if not exists(select 1 from public.notifications where resource_id=v_live_campaign and title='Transferência bancária confirmada') then
    raise exception 'F398 did not notify partner after confirmation';
  end if;

  -- B6.2: duplicate confirmation is blocked without reapplying settlement.
  v_failed:=false;
  begin
    v_result:=public.admin_confirm_partner_bank_transfer(v_live_payment,'repeat confirmation should be rejected');
  exception when others then
    v_failed:=sqlerrm='PAYMENT_NOT_PENDING';
  end;
  if not v_failed then raise exception 'B6.2 duplicate confirmation was not rejected'; end if;
  if (select count(*) from public.notifications where resource_id=v_live_campaign and title='Transferência bancária confirmada')<>1 then
    raise exception 'B6.2 duplicate confirmation created duplicate notifications';
  end if;

  -- Refund/cancel path: eligible only after 24h from settlement and uses external reference.
  update public.financial_payments set confirmed_at=now()-interval '25 hours',verified_at=now()-interval '25 hours'
    where id=v_live_payment;
  update public.partner_ad_campaigns set starts_at=now()+interval '2 days',ends_at=now()+interval '9 days'
    where id=v_live_campaign;
  v_result:=public.admin_cancel_partner_ad_campaign(v_live_campaign,'CI refund lifecycle verification','CI-REFUND-1234');
  if (select status from public.partner_ad_payment_orders where id=(select id from public.partner_ad_payment_orders where campaign_id=v_live_campaign))<>'REFUNDED'
    or (select status from public.financial_payments where id=v_live_payment)<>'REFUNDED'
    or (select status from public.financial_documents where id=v_live_doc)<>'VOID'
    or not exists(select 1 from public.partner_ad_payment_adjustments where campaign_id=v_live_campaign and external_refund_reference='CI-REFUND-1234') then
    raise exception 'B6.2 refund/cancellation did not reconcile linked financial records';
  end if;
  begin
    perform public.admin_cancel_partner_ad_campaign(v_live_campaign,'duplicate cancellation attempt','CI-REFUND-5678');
    raise exception 'B6.2 allowed a duplicate refund';
  exception when others then
    if sqlerrm<>'CAMPAIGN_ALREADY_REFUNDED' then raise; end if;
  end;
end
$test$;


-- F405: request clock starts/restarts when payment is requested, not at lead creation.
do $f405$
declare
 v_renew uuid:='70000000-0000-4000-8000-000000000001';
 v_expired uuid:='70000000-0000-4000-8000-000000000002';
 v_deadline timestamptz;
 v_failed boolean:=false;
begin
 perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
 insert into public.advertising_requests(id,status,created_at,payment_method,bank_transfer_expires_at)
 values(v_renew,'AWAITING_PAYMENT',now()-interval '3 days','BANK_TRANSFER',now()+interval '10 hours'),
       (v_expired,'AWAITING_PAYMENT',now()-interval '3 days','BANK_TRANSFER',now()-interval '1 second');

 perform public.admin_update_advertising_status('ADVERTISING_REQUEST',v_renew,'AWAITING_PAYMENT','renew transfer request',null,null,null);
 select bank_transfer_expires_at into v_deadline from public.advertising_requests where id=v_renew;
 if v_deadline < now()+interval '23 hours 59 minutes' or v_deadline > now()+interval '24 hours 1 minute' then
   raise exception 'F405 did not renew payment deadline to 24 hours: %',v_deadline;
 end if;
 if not exists(select 1 from public.advertising_admin_events where entity_id=v_renew and old_status='AWAITING_PAYMENT' and new_status='AWAITING_PAYMENT') then
   raise exception 'F405 did not audit same-state payment renewal';
 end if;

 begin
   perform public.admin_update_advertising_status('ADVERTISING_REQUEST',v_expired,'PAID','late transfer confirmation','BANK_TRANSFER','BANK-REF-1234',null);
 exception when check_violation then
   v_failed:=sqlerrm='BANK_TRANSFER_CONFIRMATION_EXPIRED';
 end;
 if not v_failed then raise exception 'F405 accepted an expired bank transfer'; end if;
 if (select status from public.advertising_requests where id=v_expired)<>'AWAITING_PAYMENT' then
   raise exception 'F405 changed status of expired request';
 end if;
end
$f405$;


-- F395/F396: a timed-out campaign payment can be reissued once, but a live attempt blocks duplicates.
do $f396$
declare
 v_campaign uuid:='30000000-0000-4000-8000-000000000003';
 v_account uuid:='10000000-0000-4000-8000-000000000001';
 v_old_payment uuid:='50000000-0000-4000-8000-000000000003';
 v_old_doc uuid:='40000000-0000-4000-8000-000000000003';
 v_order uuid:='60000000-0000-4000-8000-000000000003';
 v_new_payment uuid;
 v_result jsonb;
 v_duplicate_blocked boolean:=false;
begin
 perform set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
 insert into public.partner_ad_campaigns(id,title,account_id,price_mzn,status)
 values(v_campaign,'Reissue CI campaign',v_account,1500,'APPROVED');
 insert into public.financial_documents(id,amount_mzn,status,partner_account_id)
 values(v_old_doc,1500,'ISSUED',v_account);
 insert into public.financial_payments(
  id,partner_account_id,user_id,campaign_id,amount_mzn,currency,method,status,reference,document_id,created_at,expires_at
 ) values(v_old_payment,v_account,'20000000-0000-4000-8000-000000000001',v_campaign,1500,'MZN',
  'BANK_TRANSFER','PENDING','CI-OLD-TRANSFER',v_old_doc,now()-interval '26 hours',now()-interval '2 hours');
 insert into public.partner_ad_payment_orders(
  id,campaign_id,payment_method,status,financial_payment_id,amount_mzn,financial_document_id,account_id
 ) values(v_order,v_campaign,'BANK_TRANSFER','PENDING',v_old_payment,1500,v_old_doc,v_account);

 v_result:=public.admin_issue_partner_ad_payment(v_campaign,'BANK_TRANSFER',1500);
 v_new_payment:=(v_result->>'payment_id')::uuid;

 if (select status from public.financial_payments where id=v_old_payment)<>'FAILED' then
   raise exception 'F396 did not fail expired previous payment';
 end if;
 if (select status from public.financial_documents where id=v_old_doc)<>'VOID' then
   raise exception 'F396 did not void previous issued document';
 end if;
 if (select status from public.partner_ad_payment_orders where id=v_order)<>'PENDING'
    or (select financial_payment_id from public.partner_ad_payment_orders where id=v_order)<>v_new_payment then
   raise exception 'F396 did not replace expired order with new pending attempt';
 end if;
 if (select campaign_id from public.financial_payments where id=v_new_payment)<>v_campaign then
   raise exception 'F395 did not attach campaign_id to new financial payment';
 end if;
 if (select expires_at from public.financial_payments where id=v_new_payment) < now()+interval '23 hours 59 minutes' then
   raise exception 'F392 did not start a fresh 24h clock on reissue';
 end if;

 begin
   perform public.admin_issue_partner_ad_payment(v_campaign,'BANK_TRANSFER',1500);
 exception when others then
   v_duplicate_blocked:=sqlerrm='CAMPAIGN_PAYMENT_ALREADY_ISSUED';
 end;
 if not v_duplicate_blocked then raise exception 'F396 allowed duplicate live payment issuance'; end if;
end
$f396$;


-- F401/F395/F398: privileged RPCs retain a fixed search_path and narrow execute grants.
do $f401$
declare
 v_paths text[];
 v_oid regprocedure;
begin
 foreach v_oid in array array[
  'public.admin_issue_partner_ad_payment(uuid,text,numeric)'::regprocedure,
  'public.admin_confirm_partner_bank_transfer(uuid,text)'::regprocedure,
  'public.confirm_mpesa_partner_ad_payment(text,text,numeric,text)'::regprocedure,
  'public.fail_mpesa_partner_ad_payment(text,text,numeric,text)'::regprocedure,
  'public.admin_cancel_partner_ad_campaign(uuid,text,text)'::regprocedure,
  'public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric)'::regprocedure
 ] loop
  select proconfig into v_paths from pg_proc where oid=v_oid;
  if v_paths is null or not (array_to_string(v_paths,';') like '%search_path=pg_catalog, public, pg_temp%') then
    raise exception 'F401 hardened search_path missing for %: %',v_oid,v_paths;
  end if;
 end loop;
 if has_function_privilege('anon','public.admin_issue_partner_ad_payment(uuid,text,numeric)','EXECUTE')
    or not has_function_privilege('authenticated','public.admin_issue_partner_ad_payment(uuid,text,numeric)','EXECUTE') then
   raise exception 'F395 partner payment issuance grants are too broad or missing';
 end if;
 if has_function_privilege('anon','public.admin_confirm_partner_bank_transfer(uuid,text)','EXECUTE')
    or not has_function_privilege('authenticated','public.admin_confirm_partner_bank_transfer(uuid,text)','EXECUTE') then
   raise exception 'F398 bank transfer confirmation grants are too broad or missing';
 end if;
 if has_function_privilege('anon','public.confirm_mpesa_partner_ad_payment(text,text,numeric,text)','EXECUTE')
    or not has_function_privilege('authenticated','public.confirm_mpesa_partner_ad_payment(text,text,numeric,text)','EXECUTE') then
   raise exception 'F401 M-Pesa confirmation grants are too broad or missing';
 end if;
 if has_function_privilege('anon','public.fail_mpesa_partner_ad_payment(text,text,numeric,text)','EXECUTE')
    or not has_function_privilege('authenticated','public.fail_mpesa_partner_ad_payment(text,text,numeric,text)','EXECUTE') then
   raise exception 'F401 provider failure grants are too broad or missing';
 end if;
 if has_function_privilege('anon','public.admin_cancel_partner_ad_campaign(uuid,text,text)','EXECUTE')
    or not has_function_privilege('authenticated','public.admin_cancel_partner_ad_campaign(uuid,text,text)','EXECUTE') then
   raise exception 'F401 campaign refund grants are too broad or missing';
 end if;
 if has_function_privilege('anon','public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric)','EXECUTE')
    or not has_function_privilege('authenticated','public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric)','EXECUTE') then
   raise exception 'F401 advertising status grants are too broad or missing';
 end if;
end
$f401$;


-- B6.1 negative confirmation checks: amount/order mismatch and campaign/account mismatch
-- must fail without settling or activating the campaign.
do $f401_negative$
declare
 v_user uuid:='20000000-0000-4000-8000-000000000001';
 v_account uuid:='10000000-0000-4000-8000-000000000010';
 v_other_account uuid:='10000000-0000-4000-8000-000000000011';
 v_campaign_amount uuid:='30000000-0000-4000-8000-000000000010';
 v_campaign_account uuid:='30000000-0000-4000-8000-000000000011';
 v_payment_amount uuid:='50000000-0000-4000-8000-000000000010';
 v_payment_account uuid:='50000000-0000-4000-8000-000000000011';
 v_order_amount uuid:='60000000-0000-4000-8000-000000000010';
 v_order_account uuid:='60000000-0000-4000-8000-000000000011';
 v_blocked boolean;
begin
 perform set_config('request.jwt.claim.sub',v_user::text,true);

 -- Amount mismatch: the order amount must match the financial payment exactly.
 insert into public.partner_ad_campaigns(id,title,account_id,price_mzn,status)
 values(v_campaign_amount,'CI amount mismatch',v_account,900,'REQUESTED');
 insert into public.financial_payments(id,partner_account_id,user_id,campaign_id,amount_mzn,currency,method,status,created_at,expires_at)
 values(v_payment_amount,v_account,v_user,v_campaign_amount,1000,'MZN','BANK_TRANSFER','PENDING',now(),now()+interval '24 hours');
 insert into public.partner_ad_payment_orders(id,campaign_id,payment_method,status,financial_payment_id,amount_mzn,account_id)
 values(v_order_amount,v_campaign_amount,'BANK_TRANSFER','PENDING',v_payment_amount,900,v_account);
 v_blocked:=false;
 begin
   perform public.admin_confirm_partner_bank_transfer(v_payment_amount,'negative test amount mismatch');
 exception when others then
   v_blocked:=sqlerrm='CAMPAIGN_PAYMENT_ORDER_MISMATCH';
 end;
 if not v_blocked then raise exception 'B6.1 accepted campaign payment order amount mismatch'; end if;
 if (select status from public.financial_payments where id=v_payment_amount)<>'PENDING'
    or (select status from public.partner_ad_payment_orders where id=v_order_amount)<>'PENDING'
    or (select status from public.partner_ad_campaigns where id=v_campaign_amount)<>'REQUESTED' then
   raise exception 'B6.1 amount mismatch changed settlement/campaign state';
 end if;

 -- Campaign/account mismatch: settlement is rolled back when the payment belongs to another partner.
 insert into public.partner_ad_campaigns(id,title,account_id,price_mzn,status)
 values(v_campaign_account,'CI partner mismatch',v_account,1100,'REQUESTED');
 insert into public.financial_payments(id,partner_account_id,user_id,campaign_id,amount_mzn,currency,method,status,created_at,expires_at)
 values(v_payment_account,v_other_account,v_user,v_campaign_account,1100,'MZN','BANK_TRANSFER','PENDING',now(),now()+interval '24 hours');
 insert into public.partner_ad_payment_orders(id,campaign_id,payment_method,status,financial_payment_id,amount_mzn,account_id)
 values(v_order_account,v_campaign_account,'BANK_TRANSFER','PENDING',v_payment_account,1100,v_account);
 v_blocked:=false;
 begin
   perform public.admin_confirm_partner_bank_transfer(v_payment_account,'negative test partner mismatch');
 exception when others then
   v_blocked:=sqlerrm='CAMPAIGN_PARTNER_MISMATCH';
 end;
 if not v_blocked then raise exception 'B6.1 accepted campaign/payment partner mismatch'; end if;
 if (select status from public.financial_payments where id=v_payment_account)<>'PENDING'
    or (select status from public.partner_ad_payment_orders where id=v_order_account)<>'PENDING'
    or (select status from public.partner_ad_campaigns where id=v_campaign_account)<>'REQUESTED' then
   raise exception 'B6.1 partner mismatch changed settlement/campaign state';
 end if;
end
$f401_negative$;

-- B6.1 reference replay protection: the same bank-transfer reference cannot settle
-- a second financial payment, even when submitted against another partner account.
do $f401_reference_reuse$
declare
 v_first uuid:='50000000-0000-4000-8000-000000000020';
 v_second uuid:='50000000-0000-4000-8000-000000000021';
 v_reference text:='CI-REFERENCE-REUSE-001';
 v_rejected boolean:=false;
begin
 insert into public.financial_payments(
   id,partner_account_id,user_id,amount_mzn,currency,method,status,reference,created_at
 ) values(
   v_first,'10000000-0000-4000-8000-000000000020',
   '20000000-0000-4000-8000-000000000001',250,'MZN','BANK_TRANSFER','PENDING',v_reference,now()
 );

 begin
   insert into public.financial_payments(
     id,partner_account_id,user_id,amount_mzn,currency,method,status,reference,created_at
   ) values(
     v_second,'10000000-0000-4000-8000-000000000021',
     '20000000-0000-4000-8000-000000000001',250,'MZN','BANK_TRANSFER','PENDING',v_reference,now()
   );
 exception when unique_violation then
   v_rejected:=true;
 end;

 if not v_rejected then
   raise exception 'B6.1 accepted a reused bank-transfer reference';
 end if;
 if exists(select 1 from public.financial_payments where id=v_second) then
   raise exception 'B6.1 persisted a second payment with a reused reference';
 end if;
 if (select count(*) from public.financial_payments where reference=v_reference)<>1 then
   raise exception 'B6.1 reference replay protection did not preserve exactly one payment';
 end if;
end
$f401_reference_reuse$;

-- B6.2 authorization: the isolated fixture must enforce actual Super Admin membership,
-- not merely the presence of an authenticated user.
do $b62_authorization$
declare
 v_member uuid:='20000000-0000-4000-8000-000000000002';
 v_campaign uuid:='30000000-0000-4000-8000-000000000003';
 v_request uuid:='70000000-0000-4000-8000-000000000003';
 v_payment uuid;
 v_blocked boolean;
begin
 insert into public.platform_members(user_id,active,role) values(v_member,true,'member');
 insert into public.advertising_requests(id,status,created_at) values(v_request,'AWAITING_PAYMENT',now());
 select id into v_payment from public.financial_payments
  where campaign_id=v_campaign and status='PENDING' order by created_at desc limit 1;
 if v_payment is null then raise exception 'B6.2 authorization fixture payment missing'; end if;
 perform set_config('request.jwt.claim.sub',v_member::text,true);

 v_blocked:=false;
 begin
  perform public.admin_confirm_partner_bank_transfer(v_payment,'unauthorized member attempt');
 exception when others then v_blocked:=sqlerrm='FORBIDDEN'; end;
 if not v_blocked then raise exception 'B6.2 non-admin member confirmed a bank transfer'; end if;
 if (select status from public.financial_payments where id=v_payment)<>'PENDING' then
  raise exception 'B6.2 unauthorized confirmation changed payment state';
 end if;

 v_blocked:=false;
 begin
  perform public.admin_issue_partner_ad_payment(v_campaign,'BANK_TRANSFER',1500);
 exception when others then v_blocked:=sqlerrm='FORBIDDEN'; end;
 if not v_blocked then raise exception 'B6.2 non-admin member issued a partner payment'; end if;

 v_blocked:=false;
 begin
  perform public.admin_cancel_partner_ad_campaign('30000000-0000-4000-8000-000000000002','unauthorized member cancellation attempt','CI-UNAUTH-REF');
 exception when others then v_blocked:=sqlerrm='FORBIDDEN'; end;
 if not v_blocked then raise exception 'B6.2 non-admin member cancelled a partner campaign'; end if;

 v_blocked:=false;
 begin
  perform public.admin_update_advertising_status('ADVERTISING_REQUEST',v_request,'CANCELLED','unauthorized member status change',null,null,null);
 exception when others then v_blocked:=sqlerrm='FORBIDDEN'; end;
 if not v_blocked then raise exception 'B6.2 non-admin member changed advertising request status'; end if;
 if (select status from public.advertising_requests where id=v_request)<>'AWAITING_PAYMENT' then
  raise exception 'B6.2 unauthorized status change mutated request';
 end if;
end
$b62_authorization$;
