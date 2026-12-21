insert into auth.users(id) values
 ('20000000-0000-4000-8000-000000000001'),
 ('20000000-0000-4000-8000-000000000002') on conflict(id) do nothing;
insert into public.partner_ad_payment_orders(id,account_id,payment_method,status)
values('33333333-3333-4333-8333-333333333333','10000000-0000-4000-8000-000000000001','BANK_TRANSFER','PENDING');
insert into public.partner_account_members(account_id,user_id,active) values
 ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001',true),
 ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002',true);
insert into public.partner_ad_payment_orders(id,account_id,payment_method,status)
values
 ('44444444-4444-4444-8444-444444444444','10000000-0000-4000-8000-000000000001','MPESA','PENDING'),
 ('55555555-5555-4555-8555-555555555555','10000000-0000-4000-8000-000000000001','BANK_TRANSFER','FAILED'),
 ('66666666-6666-4666-8666-666666666666','10000000-0000-4000-8000-000000000002','BANK_TRANSFER','PENDING');

do $verify$
declare v_bucket storage.buckets%rowtype;
begin
  select * into v_bucket from storage.buckets where id='partner-payment-proofs';
  if not found or v_bucket.public or v_bucket.file_size_limit<>10485760 then
    raise exception 'B6.2 proof bucket is missing, public or has wrong size limit';
  end if;
  if not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='partner campaign proof upload') then
    raise exception 'B6.2 partner proof upload policy missing';
  end if;
  if not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='partner campaign proof read') then
    raise exception 'B6.2 partner proof read policy missing';
  end if;
  if not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='partner campaign proof orphan delete') then
    raise exception 'B6.2 orphan cleanup policy missing';
  end if;
end
$verify$;

set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
insert into storage.objects(bucket_id,name)
values('partner-payment-proofs','20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/proof.pdf');
do $deny_second_orphan$
begin
  begin
    insert into storage.objects(bucket_id,name)
    values('partner-payment-proofs','20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/orphan-second.pdf');
    raise exception 'B6.13 accepted a second direct Storage object for the same payment order';
  exception when insufficient_privilege then null;
  end;
end
$deny_second_orphan$;

do $deny_invalid_orders$
begin
  begin
    insert into storage.objects(bucket_id,name)
    values('partner-payment-proofs','20000000-0000-4000-8000-000000000001/44444444-4444-4444-8444-444444444444/mpesa.pdf');
    raise exception 'B6.2 accepted proof for a non-bank-transfer order';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into storage.objects(bucket_id,name)
    values('partner-payment-proofs','20000000-0000-4000-8000-000000000001/55555555-5555-4555-8555-555555555555/failed.pdf');
    raise exception 'B6.2 accepted proof for a failed order';
  exception when insufficient_privilege then null;
  end;
end
$deny_invalid_orders$;

reset role;
update public.partner_ad_payment_orders
set proof_path='20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/proof.pdf',
    proof_submitted_at=now(),proof_submitted_by='20000000-0000-4000-8000-000000000001',
    proof_mime_type='application/pdf',proof_size_bytes=1024
where id='33333333-3333-4333-8333-333333333333';

set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
do $deny_duplicate$
begin
  begin
    insert into storage.objects(bucket_id,name)
    values('partner-payment-proofs','20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/second.pdf');
    raise exception 'B6.2 accepted a second proof for an order with evidence';
  exception when insufficient_privilege then null;
  end;
end
$deny_duplicate$;
reset role;


-- Partner B must not read or upload into Partner A's private proof namespace.
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);
do $cross_tenant$
begin
 if exists(select 1 from public.partner_ad_payment_orders where id='33333333-3333-4333-8333-333333333333') then
  raise exception 'Partner B can read Partner A payment order';
 end if;
 if exists(select 1 from storage.objects where bucket_id='partner-payment-proofs'
   and name='20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/proof.pdf') then
  raise exception 'Partner B can read Partner A proof object';
 end if;
 begin
  insert into storage.objects(bucket_id,name)
  values('partner-payment-proofs','20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/forged.pdf');
  raise exception 'Partner B uploaded into Partner A namespace';
 exception when insufficient_privilege then null;
 end;
 insert into storage.objects(bucket_id,name)
 values('partner-payment-proofs','20000000-0000-4000-8000-000000000002/66666666-6666-4666-8666-666666666666/proof-b.pdf');
 if not exists(select 1 from public.partner_ad_payment_orders where id='66666666-6666-4666-8666-666666666666') then
  raise exception 'Partner B cannot access its own payment order';
 end if;
end
$cross_tenant$;
reset role;
update public.partner_ad_payment_orders
set proof_path='20000000-0000-4000-8000-000000000002/66666666-6666-4666-8666-666666666666/proof-b.pdf',
    proof_submitted_at=now(),proof_submitted_by='20000000-0000-4000-8000-000000000002',
    proof_mime_type='application/pdf',proof_size_bytes=2048
where id='66666666-6666-4666-8666-666666666666';
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);
do $own_proof$
begin
 if not exists(select 1 from storage.objects where bucket_id='partner-payment-proofs'
   and name='20000000-0000-4000-8000-000000000002/66666666-6666-4666-8666-666666666666/proof-b.pdf') then
  raise exception 'Partner B cannot read its own proof object';
 end if;
end
$own_proof$;
reset role;


do $constraint$
begin
  begin
    update public.partner_ad_payment_orders set proof_mime_type='text/html'
    where id='33333333-3333-4333-8333-333333333333';
    raise exception 'B6.2 accepted unsupported proof MIME type';
  exception when check_violation then null;
  end;
end
$constraint$;
