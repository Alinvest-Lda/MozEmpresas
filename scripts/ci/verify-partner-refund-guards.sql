do $verify$
declare
 v_confirm text:=pg_get_functiondef('public.admin_confirm_partner_bank_transfer(uuid,text)'::regprocedure);
 v_issue text:=pg_get_functiondef('public.admin_issue_partner_ad_payment(uuid,text,numeric)'::regprocedure);
 v_cancel text:=pg_get_functiondef('public.admin_cancel_partner_ad_campaign(uuid,text,text)'::regprocedure);
begin
 if position('v_order.proof_path is null' in v_confirm)=0
   or position('so.bucket_id=''partner-payment-proofs''' in v_confirm)=0
   or position('BANK_TRANSFER_PROOF_REQUIRED' in v_confirm)=0 then
   raise exception 'B6.3 proof settlement guard missing from rewritten RPC';
 end if;
 if position('proof_path=null' in v_issue)=0
   or position('proof_submitted_at=null' in v_issue)=0
   or position('proof_submitted_by=null' in v_issue)=0
   or position('proof_mime_type=null' in v_issue)=0
   or position('proof_size_bytes=null' in v_issue)=0 then
   raise exception 'B6.4 stale proof reset missing from rewritten RPC';
 end if;
 if position('fp.reference=v_reference' in v_cancel)=0
   or position('fp.provider_transaction_id=v_reference' in v_cancel)=0 then
   raise exception 'B6.5 financial reference collision guard missing';
 end if;
 if position('already_refunded' in v_cancel)=0
   or position('v_existing_adjustment.adjustment_type' in v_cancel)=0
   or position('v_existing_adjustment.external_refund_reference' in v_cancel)=0 then
   raise exception 'F405 stable repeated-refund result missing';
 end if;
 if position('v_payment.status<>''CONFIRMED''' in v_cancel)=0
   or position('v_payment.method is distinct from v_order.payment_method' in v_cancel)=0
   or position('v_payment.partner_account_id is distinct from v_order.account_id' in v_cancel)=0
   or position('v_payment.amount_mzn is distinct from v_order.amount_mzn' in v_cancel)=0
   or position('CAMPAIGN_PAYMENT_NOT_CONFIRMED' in v_cancel)=0 then
   raise exception 'B6.6 confirmed payment reconciliation guard missing';
 end if;
 if has_function_privilege('anon','public.admin_confirm_partner_bank_transfer(uuid,text)','EXECUTE')
   or has_function_privilege('anon','public.admin_issue_partner_ad_payment(uuid,text,numeric)','EXECUTE')
   or has_function_privilege('anon','public.admin_cancel_partner_ad_campaign(uuid,text,text)','EXECUTE') then
   raise exception 'Partner payment admin RPC unexpectedly executable by anon';
 end if;
 if not has_function_privilege('authenticated','public.admin_confirm_partner_bank_transfer(uuid,text)','EXECUTE')
   or not has_function_privilege('authenticated','public.admin_issue_partner_ad_payment(uuid,text,numeric)','EXECUTE')
   or not has_function_privilege('authenticated','public.admin_cancel_partner_ad_campaign(uuid,text,text)','EXECUTE') then
   raise exception 'Partner payment admin RPC lost authenticated execution';
 end if;

 if position('v_order.account_id is distinct from v_payment.partner_account_id' in v_confirm)=0 then
   raise exception 'Partner bank-transfer settlement does not bind payment to the order account';
 end if;
end
$verify$;
