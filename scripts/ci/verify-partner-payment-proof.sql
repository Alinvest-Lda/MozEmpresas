insert into auth.users(id) values
 ('20000000-0000-4000-8000-000000000001'),
 ('20000000-0000-4000-8000-000000000002'),
 ('20000000-0000-4000-8000-000000000003') on conflict(id) do nothing;

insert into public.partner_ad_payment_orders(id,account_id,payment_method,status)
values
 ('33333333-3333-4333-8333-333333333333','10000000-0000-4000-8000-000000000001','BANK_TRANSFER','PENDING'),
 ('66666666-6666-4666-8666-666666666666','10000000-0000-4000-8000-000000000002','BANK_TRANSFER','PENDING');
insert into public.partner_account_members(account_id,user_id,active) values
 ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001',true),
 ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002',true);

-- Historical proof objects remain private and are retained for the internal review route.
insert into storage.objects(bucket_id,name) values
 ('partner-payment-proofs','20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/proof.pdf'),
 ('partner-payment-proofs','20000000-0000-4000-8000-000000000002/66666666-6666-4666-8666-666666666666/proof-b.pdf');

do $retirement$
begin
 if exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='partner campaign proof upload')
 or exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='partner campaign proof read') then
  raise exception 'External Partner proof upload/read policy remains active';
 end if;
 if not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='partner campaign proof orphan delete') then
  raise exception 'Internal orphan-proof cleanup policy was removed';
 end if;
 if to_regprocedure('public.can_upload_partner_payment_proof(text)') is not null then
  raise exception 'External Partner proof-upload authorization RPC remains';
 end if;
 if not exists(select 1 from pg_policies where schemaname='public' and tablename='partner_ad_payment_orders' and policyname='partner ad payment order superadmin read') then
  raise exception 'Super Admin historical payment-order read policy missing';
 end if;
end
$retirement$;

set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
do $partner_a$
declare v_count integer;
begin
 select count(*) into v_count from public.partner_ad_payment_orders;
 if v_count<>0 then raise exception 'Retired Partner A identity can still read payment orders'; end if;
 begin
  insert into storage.objects(bucket_id,name)
  values('partner-payment-proofs','20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/new.pdf');
  raise exception 'Retired Partner A identity can still upload payment proof';
 exception when insufficient_privilege then null;
 end;
 if exists(select 1 from storage.objects where bucket_id='partner-payment-proofs'
   and name='20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/proof.pdf') then
  raise exception 'Retired Partner A identity can still read historical proof';
 end if;
end
$partner_a$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);
do $partner_b$
declare v_count integer;
begin
 select count(*) into v_count from public.partner_ad_payment_orders;
 if v_count<>0 then raise exception 'Retired Partner B identity can still read payment orders'; end if;
 begin
  insert into storage.objects(bucket_id,name)
  values('partner-payment-proofs','20000000-0000-4000-8000-000000000001/33333333-3333-4333-8333-333333333333/forged.pdf');
  raise exception 'Retired Partner B identity can still upload into Partner A proof namespace';
 exception when insufficient_privilege then null;
 end;
end
$partner_b$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
do $superadmin$
declare v_count integer;
begin
 select count(*) into v_count from public.partner_ad_payment_orders;
 if v_count<>2 then raise exception 'Super Admin cannot review historical partner payment orders'; end if;
end
$superadmin$;
reset role;
