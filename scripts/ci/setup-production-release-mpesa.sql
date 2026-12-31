-- A configuration saved with the rules in force before the release.
\set ON_ERROR_STOP on
begin;
insert into auth.users(id,email) values('c0000000-0000-4000-8000-000000000001','gateway@example.test');
insert into public.profiles(id,full_name) values('c0000000-0000-4000-8000-000000000001','Gateway') on conflict(id) do nothing;
insert into public.platform_members(user_id,role,active) values('c0000000-0000-4000-8000-000000000001','super_admin',true);
select set_config('request.jwt.claim.sub','c0000000-0000-4000-8000-000000000001',true);
select public.admin_save_mpesa_gateway_config(
  '{"environment":"sandbox","api_base_url":"http://api.sandbox.vm.co.mz","c2b_port":18352,"status_port":18353,"c2b_path":"/ipg/v1x/c2bPayment/singleStage/","status_path":"/ipg/v1x/queryTransactionStatus/","origin":"developer.mpesa.vm.co.mz","service_provider_code":"902809","timeout_ms":15000,"sandbox_test_amount":10}',
  repeat('a',32),E'-----BEGIN PUBLIC KEY-----\n'||repeat('B',120)||E'\n-----END PUBLIC KEY-----','Configuração anterior à libertação') is not null;
commit;
