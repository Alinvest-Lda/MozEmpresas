insert into auth.users(id) values('20000000-0000-4000-8000-000000000001');
insert into public.partner_account_members(account_id,user_id,active)
values('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001',true);
insert into public.partner_ad_payment_orders(id,account_id,payment_method,status)
values('33333333-3333-4333-8333-333333333333','10000000-0000-4000-8000-000000000001','BANK_TRANSFER','PENDING');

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

set local role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
insert into storage.objects(bucket_id,name)
values('partner-payment-proofs','20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/proof.pdf');

reset role;
update public.partner_ad_payment_orders
set proof_path='20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/proof.pdf',
    proof_submitted_at=now(),proof_submitted_by='20000000-0000-4000-8000-000000000001',
    proof_mime_type='application/pdf',proof_size_bytes=1024
where id='33333333-3333-4333-8333-333333333333';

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
