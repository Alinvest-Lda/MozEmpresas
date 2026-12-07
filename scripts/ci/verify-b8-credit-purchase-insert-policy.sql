\set ON_ERROR_STOP on
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);

-- Owner's valid M-Pesa request succeeds with package price/volume from catalogue.
insert into public.credit_purchase_requests(
 business_id,package_id,requester_user_id,status,amount_mzn,credits,
 payment_method,payment_reference
) values (
 '50000000-0000-4000-8000-000000000001',
 '60000000-0000-4000-8000-000000000001',
 '00000000-0000-4000-8000-000000000001',
 'PAYMENT_PENDING',500,100,'MPESA','MEABCDEF123456'
);

-- A manager in the business may submit a bank-transfer request only with
-- an uploaded proof object owned by the same authenticated user.
insert into public.credit_purchase_requests(
 business_id,package_id,requester_user_id,status,amount_mzn,credits,
 payment_method,payment_reference,proof_path
) values (
 '50000000-0000-4000-8000-000000000002',
 '60000000-0000-4000-8000-000000000001',
 '00000000-0000-4000-8000-000000000001',
 'REQUESTED',500,100,'BANK_TRANSFER','MEABCDEF123457',
 '00000000-0000-4000-8000-000000000001/70000000-0000-4000-8000-000000000001.pdf'
);

do $$
begin
  begin
    insert into public.credit_purchase_requests(business_id,package_id,requester_user_id,status,amount_mzn,credits,payment_method,payment_reference)
    values('50000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001','PAYMENT_PENDING',1,100,'MPESA','MEABCDEF123458');
    raise exception 'ASSERTION_FAILED: forged package price was accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.credit_purchase_requests(business_id,package_id,requester_user_id,status,amount_mzn,credits,payment_method,payment_reference)
    values('50000000-0000-4000-8000-000000000003','60000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001','PAYMENT_PENDING',500,100,'MPESA','MEABCDEF123459');
    raise exception 'ASSERTION_FAILED: non-member business request was accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.credit_purchase_requests(business_id,package_id,requester_user_id,status,amount_mzn,credits,payment_method,payment_reference,proof_path)
    values('50000000-0000-4000-8000-000000000002','60000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001','REQUESTED',500,100,'BANK_TRANSFER','MEABCDEF123460','00000000-0000-4000-8000-000000000001/70000000-0000-4000-8000-000000000099.pdf');
    raise exception 'ASSERTION_FAILED: missing bank proof object was accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.credit_purchase_requests(business_id,package_id,requester_user_id,status,amount_mzn,credits,payment_method,payment_reference)
    values('50000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000001','PAYMENT_PENDING',900,200,'MPESA','MEABCDEF123461');
    raise exception 'ASSERTION_FAILED: inactive package was accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.credit_purchase_requests(business_id,package_id,requester_user_id,status,amount_mzn,credits,payment_method,payment_reference,provider_transaction_id)
    values('50000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001','PAYMENT_PENDING',500,100,'MPESA','MEABCDEF123462','FORGED-PROVIDER-ID');
    raise exception 'ASSERTION_FAILED: forged provider evidence was accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.credit_purchase_requests(business_id,package_id,requester_user_id,status,amount_mzn,credits,payment_method,payment_reference,created_at,updated_at)
    values('50000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001','PAYMENT_PENDING',500,100,'MPESA','MEABCDEF123463',now()-interval '25 hours',now()-interval '25 hours');
    raise exception 'ASSERTION_FAILED: backdated request was accepted';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
do $$
begin
  if (select count(*) from public.credit_purchase_requests) <> 2 then
    raise exception 'ASSERTION_FAILED: unexpected credit purchase request count';
  end if;
end $$;
