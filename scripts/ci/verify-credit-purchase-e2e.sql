set request.jwt.claim.role='service_role';

do $begin$
declare v jsonb;
begin
 v:=public.begin_mpesa_credit_purchase('20000000-0000-4000-8000-000000000001','258841234567','902809');
 if (v->>'started')::boolean is not true or v->>'payment_reference'<>'CRD001' or (v->>'amount_mzn')::numeric<>500 then raise exception 'B6.12 initiation reservation/payload failed'; end if;
 v:=public.begin_mpesa_credit_purchase('20000000-0000-4000-8000-000000000001','258841234567','902809');
 if (v->>'already_started')::boolean is not true then raise exception 'B6.12 duplicate initiation was not blocked'; end if;
 begin
   perform public.begin_mpesa_credit_purchase('20000000-0000-4000-8000-000000000002','258841234567','902809');
   raise exception 'TEST: bank transfer request entered M-Pesa initiation';
 exception when raise_exception then
   if sqlerrm<>'CREDIT_PURCHASE_PAYMENT_METHOD_MISMATCH' then raise; end if;
 end;
 begin
   perform public.confirm_mpesa_credit_purchase('CRD002','TX-BANK-001',500,'MZN','{}'::jsonb);
   raise exception 'TEST: direct M-Pesa confirmation settled a bank-transfer request';
 exception when raise_exception then
   if sqlerrm<>'CREDIT_PURCHASE_PAYMENT_METHOD_MISMATCH' then raise; end if;
 end;
 begin
   perform public.begin_mpesa_credit_purchase('20000000-0000-4000-8000-000000000001','258841234567','902809');
   -- This second call should return already_started, not reserve another request.
 exception when others then raise; end;
 begin
   perform public.begin_mpesa_credit_purchase('20000000-0000-4000-8000-000000000001','258841234567','bad');
   raise exception 'TEST: invalid provider shortcode accepted';
 exception when invalid_parameter_value then
   if sqlerrm<>'INVALID_MPESA_CREDIT_PURCHASE_INPUT' then raise; end if;
 end;
 v:=public.finish_mpesa_credit_purchase_initiation('20000000-0000-4000-8000-000000000001','ACCEPTED','CONV-CRD001','INS-0','Accepted');
 if (v->>'updated')::boolean is not true then raise exception 'B6.12 accepted initiation result not persisted'; end if;
 v:=public.finish_mpesa_credit_purchase_initiation('20000000-0000-4000-8000-000000000001','REJECTED',null,'INS-1','late duplicate');
 if (v->>'already_recorded')::boolean is not true then raise exception 'B6.12 duplicate initiation result overwrote state'; end if;
 v:=public.reconcile_mpesa_credit_purchase('20000000-0000-4000-8000-000000000001','CRD001','TX-CRD001','Completed','INS-0','Completed',now(),'{}'::jsonb);
 if (v->>'settled')::boolean is not true then raise exception 'B6.12 authenticated Completed status did not settle'; end if;
 v:=public.reconcile_mpesa_credit_purchase('20000000-0000-4000-8000-000000000001','CRD001','TX-CRD001','Completed','INS-0','Duplicate',now(),'{}'::jsonb);
 if (v->>'already_processed')::boolean is not true then raise exception 'B6.12 repeat settlement was not idempotent'; end if;
 begin
   perform public.reconcile_mpesa_credit_purchase('20000000-0000-4000-8000-000000000001','WRONG','TX-OTHER','Completed','INS-0','Wrong ref',now(),'{}'::jsonb);
   raise exception 'TEST: wrong returned reference accepted';
 exception when raise_exception then
   if sqlerrm<>'CREDIT_PURCHASE_REFERENCE_MISMATCH' then raise; end if;
 end;
 v:=public.begin_mpesa_credit_purchase('20000000-0000-4000-8000-000000000003','258841234567','902809');
 perform public.finish_mpesa_credit_purchase_initiation('20000000-0000-4000-8000-000000000003','ACCEPTED','CONV-CRD003','INS-0','Accepted');
 v:=public.reconcile_mpesa_credit_purchase('20000000-0000-4000-8000-000000000003','CRD003',null,'Cancelled','INS-0','Cancelled',now(),'{}'::jsonb);
 if (v->>'settled')::boolean is not false or (select status from public.credit_purchase_requests where id='20000000-0000-4000-8000-000000000003')<>'CANCELLED' then raise exception 'B6.12 Cancelled status did not close without settlement'; end if;
 perform public.begin_mpesa_credit_purchase('20000000-0000-4000-8000-000000000004','258841234567','902809');
 perform public.finish_mpesa_credit_purchase_initiation('20000000-0000-4000-8000-000000000004','ACCEPTED','CONV-CRD004','INS-0','Accepted');
 v:=public.reconcile_mpesa_credit_purchase('20000000-0000-4000-8000-000000000004','CRD004',null,'Expired','INS-0','Expired',now(),'{}'::jsonb);
 if (v->>'settled')::boolean is not false or (select status from public.credit_purchase_requests where id='20000000-0000-4000-8000-000000000004')<>'CANCELLED' then raise exception 'B6.12 Expired status did not close without settlement'; end if;
 perform public.begin_mpesa_credit_purchase('20000000-0000-4000-8000-000000000005','258841234567','902809');
 perform public.finish_mpesa_credit_purchase_initiation('20000000-0000-4000-8000-000000000005','UNKNOWN',null,null,'ambiguous');
 v:=public.reconcile_mpesa_credit_purchase('20000000-0000-4000-8000-000000000005','CRD005','TX-CRD005','Completed','INS-1','Not confirmed',now(),'{}'::jsonb);
 if (v->>'settled')::boolean is not false or (select status from public.credit_purchase_requests where id='20000000-0000-4000-8000-000000000005')<>'PAYMENT_PENDING' then raise exception 'B6.12 non-INS-0 result incorrectly settled'; end if;
end
$begin$;

do $assert_financial$
begin
 if (select balance_credits from public.business_credit_wallets where business_id='10000000-0000-4000-8000-000000000001')<>100 then raise exception 'B6.12 wallet balance incorrect'; end if;
 if (select count(*) from public.credit_transactions where reference_id='20000000-0000-4000-8000-000000000001' and type='PURCHASE')<>1 then raise exception 'B6.12 ledger purchase event missing/duplicated'; end if;
 if (select count(*) from public.credit_payment_events where provider_transaction_id='TX-CRD001')<>1 then raise exception 'B6.12 payment event missing/duplicated'; end if;
 if (select count(*) from public.business_credit_wallets where business_id in ('10000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000004','10000000-0000-4000-8000-000000000005'))<>0 then raise exception 'B6.12 terminal/pending requests created wallets'; end if;
 if has_function_privilege('anon','public.begin_mpesa_credit_purchase(uuid,text,text)','EXECUTE')
  or has_function_privilege('authenticated','public.begin_mpesa_credit_purchase(uuid,text,text)','EXECUTE')
  or not has_function_privilege('service_role','public.begin_mpesa_credit_purchase(uuid,text,text)','EXECUTE')
  or has_function_privilege('anon','public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamptz,jsonb)','EXECUTE')
  or has_function_privilege('authenticated','public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamptz,jsonb)','EXECUTE')
  or not has_function_privilege('service_role','public.reconcile_mpesa_credit_purchase(uuid,text,text,text,text,text,timestamptz,jsonb)','EXECUTE') then
   raise exception 'B6.12 service-role-only RPC grants incorrect';
 end if;
end
$assert_financial$;

insert into public.platform_members(user_id,active,role) values('90000000-0000-4000-8000-000000000001',true,'super_admin');
insert into private.mpesa_gateway_callback_events(provider_transaction_id,third_party_reference,original_conversation_id,result_code,result_description,processing_status,delivery_count,first_received_at,last_received_at)
values
 ('CALLBACK-TX-1','CRD001','CONV-CRD001','INS-0','Completed','RECEIVED',1,now(),now()),
 ('CALLBACK-TX-2','UNRELATED','CONV-OTHER','INS-0','Other','RECEIVED',1,now(),now());
set request.jwt.claim.sub='90000000-0000-4000-8000-000000000001';
set request.jwt.claim.role='authenticated';
do $admin_audit$
declare v_count integer;
begin
 select count(*) into v_count from public.admin_list_mpesa_credit_gateway_callbacks(100);
 if v_count<>1 then raise exception 'B6.12 Super Admin callback list did not scope to M-Pesa credit references'; end if;
end
$admin_audit$;
-- Manual settlement boundary: only a timely bank transfer with evidence can be approved.
do $manual_guards$
declare v jsonb;
begin
 begin
  perform public.admin_decide_credit_purchase('20000000-0000-4000-8000-000000000005','APPROVE','manual M-Pesa');
  raise exception 'TEST: manual M-Pesa approval accepted';
 exception when raise_exception then
  if sqlerrm<>'MPESA_CALLBACK_REQUIRED' then raise; end if;
 end;
 begin
  perform public.admin_decide_credit_purchase('20000000-0000-4000-8000-000000000002','APPROVE','missing proof');
  raise exception 'TEST: bank transfer without proof approved';
 exception when raise_exception then
  if sqlerrm<>'BANK_TRANSFER_PROOF_REQUIRED' then raise; end if;
 end;
 update public.credit_purchase_requests
 set proof_path='10000000-0000-4000-8000-000000000009/missing.pdf'
 where id='20000000-0000-4000-8000-000000000009';
 begin
  perform public.admin_decide_credit_purchase('20000000-0000-4000-8000-000000000009','APPROVE','missing storage object');
  raise exception 'TEST: bank transfer with missing Storage object approved';
 exception when raise_exception then
  if sqlerrm<>'BANK_TRANSFER_PROOF_REQUIRED' then raise; end if;
 end;
 begin
  perform public.admin_decide_credit_purchase('20000000-0000-4000-8000-000000000007','APPROVE','expired proof');
  raise exception 'TEST: expired bank transfer approved';
 exception when raise_exception then
  if sqlerrm<>'BANK_TRANSFER_CONFIRMATION_EXPIRED' then raise; end if;
 end;
 begin
  perform public.admin_decide_credit_purchase('20000000-0000-4000-8000-000000000008','APPROVE','unsupported');
  raise exception 'TEST: unsupported payment method approved';
 exception when raise_exception then
  if sqlerrm<>'UNSUPPORTED_PAYMENT_METHOD' then raise; end if;
 end;
 update public.credit_purchase_requests
 set proof_path='10000000-0000-4000-8000-000000000006/CRD006.pdf'
 where id='20000000-0000-4000-8000-000000000006';
 insert into storage.objects(bucket_id,name)
 values('payment-proofs','10000000-0000-4000-8000-000000000006/CRD006.pdf');
 v:=public.admin_decide_credit_purchase('20000000-0000-4000-8000-000000000006','APPROVE','proof verified');
 if v->>'status'<>'PAID' or (v->>'credits_added')::integer<>100 then
  raise exception 'B6.10 verified bank transfer did not settle';
 end if;
 if (select balance_credits from public.business_credit_wallets where business_id='10000000-0000-4000-8000-000000000006')<>100
   or (select count(*) from public.credit_transactions where reference_id='20000000-0000-4000-8000-000000000006' and type='PURCHASE')<>1 then
  raise exception 'B6.10 manual bank transfer did not create exactly one wallet credit ledger entry';
 end if;
 if exists(select 1 from public.business_credit_wallets where business_id='10000000-0000-4000-8000-000000000005') then
  raise exception 'B6.10 manual M-Pesa rejection created a wallet';
 end if;
end
$manual_guards$;
reset role;

reset role;

do $privileges$
begin
 if has_function_privilege('anon','public.admin_list_mpesa_credit_gateway_callbacks(integer)','EXECUTE')
   or not has_function_privilege('authenticated','public.admin_list_mpesa_credit_gateway_callbacks(integer)','EXECUTE') then
   raise exception 'B6.12 Super Admin audit RPC grants incorrect';
 end if;
end
$privileges$;

set request.jwt.claim.sub='90000000-0000-4000-8000-000000000002';
do $deny_non_admin_audit$
begin
 begin
  perform * from public.admin_list_mpesa_credit_gateway_callbacks(100);
  raise exception 'TEST: non-Super Admin read M-Pesa callback audit';
 exception when raise_exception then
  if sqlerrm<>'FORBIDDEN' then raise; end if;
 end;
end
$deny_non_admin_audit$;
