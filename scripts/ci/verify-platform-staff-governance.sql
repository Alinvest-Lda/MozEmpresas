-- Retired Partner proof submission is removed, while financial evidence is retained.
do $partner_payment_proof_retirement$
declare v_policy text;
begin
 if to_regprocedure('public.can_upload_partner_payment_proof(text)') is not null then
  raise exception 'Retired Partner proof upload RPC remains callable';
 end if;
 if exists(select 1 from pg_policies where schemaname='storage' and tablename='objects'
   and policyname in ('partner campaign proof upload','partner campaign proof read')) then
  raise exception 'Retired Partner proof storage policies remain';
 end if;
 if exists(select 1 from pg_policies where schemaname='public' and tablename='partner_ad_payment_orders'
   and policyname='partner ad payment order owner read') then
  raise exception 'External Partner payment-order read policy remains';
 end if;
 select qual into v_policy from pg_policies
 where schemaname='public' and tablename='partner_ad_payment_orders'
   and policyname='partner_ad_payment_orders_backoffice_read';
 if v_policy is null or v_policy not ilike '%has_platform_permission%' 
   or v_policy not ilike '%partners.view%' then
  raise exception 'Historical payment orders are not restricted to authorised Partner backoffice readers';
 end if;
 if not exists(select 1 from public.partner_ad_payment_orders
   where id='61000000-0000-4000-8000-000000000001' and status='PENDING') then
  raise exception 'Historical Partner payment order was not preserved';
 end if;
end
$partner_payment_proof_retirement$;

-- The entitlement status RPC is callable only by authenticated staff and
-- runs with a fixed search_path because it writes the immutable audit ledger.
do $entitlement_rpc_grants$
declare v_oid oid;
begin
 v_oid:=to_regprocedure('public.admin_update_partner_entitlement_status(uuid,text,text)');
 if v_oid is null then raise exception 'Partner entitlement status RPC is missing'; end if;
 if not has_function_privilege('authenticated',v_oid,'EXECUTE')
   or has_function_privilege('anon',v_oid,'EXECUTE') then
  raise exception 'Partner entitlement status RPC grants are incorrect';
 end if;
 if not (select prosecdef from pg_proc where oid=v_oid) then
  raise exception 'Partner entitlement status RPC must use a guarded definer context';
 end if;
end
$entitlement_rpc_grants$;

-- Contract renewal writes an operational audit row under a narrowly guarded definer context.
do $renewal_rpc_grants$
declare v_oid oid;
begin
 v_oid:=to_regprocedure('public.admin_update_partner_contract_renewal_f363(uuid,text,date,uuid,text)');
 if v_oid is null then raise exception 'Partner contract renewal RPC is missing'; end if;
 if not has_function_privilege('authenticated',v_oid,'EXECUTE')
   or has_function_privilege('anon',v_oid,'EXECUTE') then
  raise exception 'Partner contract renewal RPC grants are incorrect';
 end if;
 if not (select prosecdef from pg_proc where oid=v_oid) then
  raise exception 'Partner contract renewal RPC must use a guarded definer context';
 end if;
end
$renewal_rpc_grants$;

-- Verify platform staff directory, guarded transitions, session revocation and audit.
do $grants$
begin
 if not has_function_privilege('authenticated','public.admin_set_platform_staff_active(uuid,boolean,text)','EXECUTE')
   or not has_function_privilege('authenticated','public.admin_list_platform_staff_governance()','EXECUTE')
   or not has_function_privilege('authenticated','public.admin_set_platform_staff_role(uuid,text,text)','EXECUTE')
   or not has_function_privilege('authenticated','public.admin_add_platform_staff(uuid,text,text)','EXECUTE') then
   raise exception 'Authenticated role lacks expected RPC execute grant';
 end if;
 if has_function_privilege('anon','public.admin_set_platform_staff_active(uuid,boolean,text)','EXECUTE')
   or has_function_privilege('anon','public.admin_list_platform_staff_governance()','EXECUTE')
   or has_function_privilege('anon','public.admin_set_platform_staff_role(uuid,text,text)','EXECUTE')
   or has_function_privilege('anon','public.admin_add_platform_staff(uuid,text,text)','EXECUTE') then
   raise exception 'Anonymous role can execute staff governance RPC';
 end if;
 if not (select relrowsecurity from pg_class where oid='public.platform_staff_audit_log'::regclass) then
   raise exception 'Staff audit log RLS is not enabled';
 end if;
 -- All privileged staff-governance endpoints must remain SECURITY DEFINER
 -- with an explicit, fixed search_path ending in pg_temp.
 if exists (
   select 1
   from unnest(array[
     'public.admin_set_platform_staff_active(uuid,boolean,text)',
     'public.admin_list_platform_staff_governance()',
     'public.admin_set_platform_staff_role(uuid,text,text)',
     'public.admin_add_platform_staff(uuid,text,text)'
   ]) as signatures(signature)
   cross join lateral (select to_regprocedure(signatures.signature) as oid) resolved
   where resolved.oid is null
      or not (select prosecdef from pg_proc where pg_proc.oid=resolved.oid)
      or not exists (
        select 1 from pg_proc p
        where p.oid=resolved.oid
          and p.proconfig is not null
          and exists (
            select 1 from unnest(p.proconfig) as config(setting)
            where setting like 'search_path=%'
              and setting like '%pg_temp'
          )
      )
 ) then
   raise exception 'Staff governance SECURITY DEFINER/search_path configuration is unsafe';
 end if;
end
$grants$;

set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000001',false);
do $authorized$
declare v_result jsonb; v_count integer;
begin
 select count(*) into v_count from public.admin_list_platform_staff_governance();
 if v_count <> 8 then raise exception 'Directory did not include every seeded active staff role'; end if;

 v_result := public.admin_set_platform_staff_active(
  '40000000-0000-4000-8000-000000000002',false,'Revogação de acesso validada');
 if v_result->>'active_to' <> 'false' then raise exception 'Staff deactivation result incorrect'; end if;
 if (select count(*) from public.platform_staff_audit_log where target_user_id='40000000-0000-4000-8000-000000000002') <> 1 then
  raise exception 'Staff transition was not audited';
 end if;

 v_result := public.admin_set_platform_staff_active(
  '40000000-0000-4000-8000-000000000002',true,'Restauro de acesso validado');
 if v_result->>'active_to' <> 'true' then raise exception 'Staff reactivation result incorrect'; end if;

 begin
  perform public.admin_set_platform_staff_active(
   '40000000-0000-4000-8000-000000000001',false,'Tentativa de auto-revogação');
  raise exception 'Self-revocation unexpectedly succeeded';
 exception when insufficient_privilege then
  if sqlerrm <> 'SELF_STAFF_REVOCATION_FORBIDDEN' then raise; end if;
 end;
end
$authorized$;

-- Authenticated support staff can call the RPC endpoint but cannot perform
-- privileged governance actions or read the staff governance directory.
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000002',false);
do $support_denied$
begin
 begin
  perform public.admin_set_platform_staff_active(
   '40000000-0000-4000-8000-000000000003',false,'Tentativa sem privilégio');
  raise exception 'Support staff unexpectedly changed platform staff status';
 exception when insufficient_privilege then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;
 begin
  perform count(*) from public.admin_list_platform_staff_governance();
  raise exception 'Support staff unexpectedly read staff governance directory';
 exception when insufficient_privilege then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;
 if (select active from public.platform_members where user_id='40000000-0000-4000-8000-000000000003') is distinct from true then
  raise exception 'Denied support action changed target membership';
 end if;
 if exists(select 1 from public.platform_staff_audit_log where actor_user_id='40000000-0000-4000-8000-000000000002') then
  raise exception 'Denied support action created an audit event';
 end if;
end
$support_denied$;

-- A normal authenticated user with no platform membership is also denied.
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000004',false);
do $ordinary_denied$
begin
 begin
  perform public.admin_set_platform_staff_active(
   '40000000-0000-4000-8000-000000000001',false,'Tentativa de utilizador');
  raise exception 'Ordinary user unexpectedly changed platform staff status';
 exception when insufficient_privilege then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;
 begin
  perform count(*) from public.admin_list_platform_staff_governance();
  raise exception 'Ordinary user unexpectedly read staff governance directory';
 exception when insufficient_privilege then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;
 if (select active from public.platform_members where user_id='40000000-0000-4000-8000-000000000001') is distinct from true then
  raise exception 'Denied ordinary-user action changed target membership';
 end if;
 if exists(select 1 from public.platform_staff_audit_log where actor_user_id='40000000-0000-4000-8000-000000000004') then
  raise exception 'Denied ordinary-user action created an audit event';
 end if;
end
$ordinary_denied$;

reset role;

reset role;


-- Only the Super Admin can assign roles and onboard existing active accounts.
set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000001',false);
do $role_assignment$
declare v_result jsonb;
begin
 v_result := public.admin_set_platform_staff_role(
  '40000000-0000-4000-8000-000000000002','partnerships_manager','Atribuição de gestor de parcerias');
 if v_result->>'role_from' <> 'support' or v_result->>'role_to' <> 'partnerships_manager' then
  raise exception 'Staff role transition result incorrect';
 end if;
 if not exists(select 1 from public.platform_staff_audit_log where target_user_id='40000000-0000-4000-8000-000000000002' and role_from='support' and role_to='partnerships_manager') then
  raise exception 'Role transition was not audited with old and new roles';
 end if;

 v_result := public.admin_add_platform_staff(
  '40000000-0000-4000-8000-000000000004','auditor','Acesso de auditoria aprovado');
 if v_result->>'role' <> 'auditor' or v_result->>'active' <> 'true' then
  raise exception 'New staff onboarding result incorrect';
 end if;
 if not exists(select 1 from public.platform_members where user_id='40000000-0000-4000-8000-000000000004' and role='auditor' and active) then
  raise exception 'New staff membership was not created';
 end if;
 if not exists(select 1 from public.platform_staff_audit_log where target_user_id='40000000-0000-4000-8000-000000000004' and role_from is null and role_to='auditor') then
  raise exception 'New staff onboarding was not audited';
 end if;
end
$role_assignment$;
reset role;

-- Exercise the actual DB-backed permission function for every internal role.
set role authenticated;
do $role_permission_matrix$
declare
 v_user uuid;
 v_role text;
 v_permission text;
 v_expected boolean;
 v_actual boolean;
begin
 for v_user,v_role,v_permission,v_expected in
  select user_id::uuid,role,permission,expected
  from (values
   ('40000000-0000-4000-8000-000000000001','super_admin','platform.users.manage',true),
   ('40000000-0000-4000-8000-000000000001','super_admin','partners.contracts.approve',true),
   ('40000000-0000-4000-8000-000000000001','super_admin','partners.exclusivity.approve',true),
   ('40000000-0000-4000-8000-000000000001','super_admin','commercial.manage',true),
   ('40000000-0000-4000-8000-000000000001','super_admin','system.settings.manage',true),
   ('40000000-0000-4000-8000-000000000006','system_admin','platform.users.view',true),
   ('40000000-0000-4000-8000-000000000006','system_admin','partners.manage',true),
   ('40000000-0000-4000-8000-000000000006','system_admin','partners.exclusivity.manage',true),
   ('40000000-0000-4000-8000-000000000006','system_admin','platform.users.manage',false),
   ('40000000-0000-4000-8000-000000000006','system_admin','partners.contracts.approve',false),
   ('40000000-0000-4000-8000-000000000006','system_admin','partners.exclusivity.approve',false),
   ('40000000-0000-4000-8000-000000000006','system_admin','commercial.manage',false),
   ('40000000-0000-4000-8000-000000000007','operations_manager','businesses.manage',true),
   ('40000000-0000-4000-8000-000000000007','operations_manager','opportunities.manage',true),
   ('40000000-0000-4000-8000-000000000007','operations_manager','partners.view',false),
   ('40000000-0000-4000-8000-000000000007','operations_manager','partners.manage',false),
   ('40000000-0000-4000-8000-000000000007','operations_manager','commercial.manage',false),
   ('40000000-0000-4000-8000-000000000008','content_manager','content.manage',true),
   ('40000000-0000-4000-8000-000000000008','content_manager','listings.manage',true),
   ('40000000-0000-4000-8000-000000000008','content_manager','businesses.manage',false),
   ('40000000-0000-4000-8000-000000000008','content_manager','partners.manage',false),
   ('40000000-0000-4000-8000-000000000008','content_manager','commercial.manage',false),
   ('40000000-0000-4000-8000-000000000009','commercial_manager','commercial.manage',true),
   ('40000000-0000-4000-8000-000000000009','commercial_manager','partners.view',true),
   ('40000000-0000-4000-8000-000000000009','commercial_manager','partners.referrals.manage',true),
   ('40000000-0000-4000-8000-000000000009','commercial_manager','partners.manage',false),
   ('40000000-0000-4000-8000-000000000009','commercial_manager','partners.contracts.approve',false),
   ('40000000-0000-4000-8000-000000000009','commercial_manager','platform.users.manage',false),
   ('40000000-0000-4000-8000-000000000002','partnerships_manager','partners.view',true),
   ('40000000-0000-4000-8000-000000000002','partnerships_manager','partners.manage',true),
   ('40000000-0000-4000-8000-000000000002','partnerships_manager','partners.contracts.manage',true),
   ('40000000-0000-4000-8000-000000000002','partnerships_manager','partners.reports.manage',true),
   ('40000000-0000-4000-8000-000000000002','partnerships_manager','commercial.manage',false),
   ('40000000-0000-4000-8000-000000000002','partnerships_manager','partners.contracts.approve',false),
   ('40000000-0000-4000-8000-000000000002','partnerships_manager','partners.exclusivity.approve',false),
   ('40000000-0000-4000-8000-000000000010','intelligence_analyst','partners.view',true),
   ('40000000-0000-4000-8000-000000000010','intelligence_analyst','partners.intelligence.view',true),
   ('40000000-0000-4000-8000-000000000010','intelligence_analyst','analytics.view',true),
   ('40000000-0000-4000-8000-000000000010','intelligence_analyst','partners.manage',false),
   ('40000000-0000-4000-8000-000000000010','intelligence_analyst','commercial.manage',false),
   ('40000000-0000-4000-8000-000000000010','intelligence_analyst','partners.reports.manage',false),
   ('40000000-0000-4000-8000-000000000004','auditor','partners.view',true),
   ('40000000-0000-4000-8000-000000000004','auditor','platform.audit.view',true),
   ('40000000-0000-4000-8000-000000000004','auditor','analytics.view',true),
   ('40000000-0000-4000-8000-000000000004','auditor','partners.manage',false),
   ('40000000-0000-4000-8000-000000000004','auditor','commercial.manage',false),
   ('40000000-0000-4000-8000-000000000004','auditor','partners.intelligence.view',false)
  ) as matrix(user_id,role,permission,expected)
 loop
  perform set_config('request.jwt.claim.sub',v_user::text,true);
  select public.has_platform_permission(v_permission) into v_actual;
  if v_actual is distinct from v_expected then
   raise exception 'Role % permission % expected %, received %',v_role,v_permission,v_expected,v_actual;
  end if;
 end loop;
end
$role_permission_matrix$;
reset role;

-- Negative E2E for administrative SECURITY DEFINER RPCs: an Intelligence
-- Analyst can view Partners but cannot govern staff or mutate Partner records.
set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000010',false);
do $granular_admin_rpc_denials$
begin
 begin
  perform public.admin_set_platform_staff_role(
   '40000000-0000-4000-8000-000000000002','content_manager','Denied role escalation attempt');
  raise exception 'Analyst unexpectedly changed a staff role';
 exception when insufficient_privilege then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;
 begin
  perform public.admin_add_platform_staff(
   '40000000-0000-4000-8000-000000000005','auditor','Denied staff onboarding attempt');
  raise exception 'Analyst unexpectedly onboarded platform staff';
 exception when insufficient_privilege then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;
 begin
  perform public.admin_update_partner_account(
   '60000000-0000-4000-8000-000000000001','Nome adulterado',null,null,null,null,
   null,null,'MANAGED','ACTIVE',null,null,'Denied Partner mutation attempt');
  raise exception 'Analyst unexpectedly modified a Partner account';
 exception when insufficient_privilege then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;
 if (select role from public.platform_members
     where user_id='40000000-0000-4000-8000-000000000002') <> 'partnerships_manager' then
  raise exception 'Denied role assignment changed the target role';
 end if;
 if exists(select 1 from public.platform_members
           where user_id='40000000-0000-4000-8000-000000000005') then
  raise exception 'Denied staff onboarding created a platform membership';
 end if;
 if (select name from public.partner_accounts
     where id='60000000-0000-4000-8000-000000000001') <> 'Parceiro de Teste' then
  raise exception 'Denied Partner RPC changed institutional data';
 end if;
 if exists(select 1 from public.platform_staff_audit_log
           where actor_user_id='40000000-0000-4000-8000-000000000010') then
  raise exception 'Denied administrative RPC created a governance audit record';
 end if;
end
$granular_admin_rpc_denials$;
reset role;

-- Session revocation is checked as the database owner, not as an application user.
do $sessions$
begin
 if exists(select 1 from auth.sessions where user_id='40000000-0000-4000-8000-000000000002') then
  raise exception 'Staff sessions were not revoked';
 end if;
end
$sessions$;

-- The audit log is append-only even for its table owner through the trigger.
do $immutable$
begin
 begin
  update public.platform_staff_audit_log set reason='alterado';
  raise exception 'Audit UPDATE unexpectedly succeeded';
 exception when others then
  if sqlerrm <> 'PLATFORM_STAFF_AUDIT_IMMUTABLE' then raise; end if;
 end;
end
$immutable$;


-- External Partner SaaS retirement preserves the institutional entity but
-- disables invitations and memberships while preserving the institutional entity.
do $partner_portal_retirement$
begin
 if not exists(select 1 from public.partner_accounts where id='60000000-0000-4000-8000-000000000001') then
  raise exception 'Institutional partner record was deleted';
 end if;
 if exists(select 1 from public.partner_account_members where account_id='60000000-0000-4000-8000-000000000001' and active) then
  raise exception 'External partner membership remained active';
 end if;
 if exists(select 1 from private.partner_access_grants where status='PENDING') then
  raise exception 'Pending partner invitation remained claimable';
 end if;
 if exists(select 1 from auth.sessions where user_id='40000000-0000-4000-8000-000000000005') then
  raise exception 'External partner sessions were not revoked';
 end if;
 if to_regprocedure('public.partner_access_claim(text,uuid)') is not null
   or to_regprocedure('public.partner_access_validate(text)') is not null
   or to_regprocedure('public.partner_access_create(text,text,timestamp with time zone,uuid)') is not null
   or to_regprocedure('public.partner_access_create(text,text,timestamp with time zone)') is not null then
  raise exception 'External partner invitation RPC remains in the database';
 end if;
 if to_regprocedure('public.partner_account_members_list()') is not null
   or to_regprocedure('public.partner_account_profile()') is not null
   or to_regprocedure('public.partner_ad_campaign_metrics()') is not null
   or to_regprocedure('public.partner_ad_campaigns_list()') is not null
   or to_regprocedure('public.partner_ad_products_list()') is not null
   or to_regprocedure('public.partner_entitlements_list()') is not null then
  raise exception 'Retired external Partner read RPC remains in the database';
 end if;
 if to_regprocedure('public.partner_change_opportunity_status_f372(uuid,text)') is not null
   or to_regprocedure('public.partner_change_application_status_f372(uuid,text)') is not null
   or to_regprocedure('public.partner_ad_request(uuid,text,text,timestamp with time zone,timestamp with time zone,jsonb)') is not null
   or to_regprocedure('public.partner_account_context()') is not null then
  raise exception 'Retired external Partner action RPC remains in the database';
 end if;
 if to_regprocedure('public.admin_update_partner_ad_product_credit_price(uuid,integer)') is not null
   or to_regprocedure('public.admin_issue_partner_ad_payment(uuid,text,numeric)') is not null
   or to_regprocedure('public.admin_issue_partner_ad_payment(uuid,text)') is not null then
  raise exception 'Retired Partner credit/payment-order initiation RPC remains in the database';
 end if;
 if exists(select 1 from information_schema.columns where table_schema='public' and table_name='partner_ad_products' and column_name='credit_price') then
  raise exception 'Retired Partner ad credit price remains in the product schema';
 end if;
 if exists(select 1 from information_schema.columns where table_schema='public' and table_name='partner_accounts' and column_name='portal_enabled') then
  raise exception 'Retired portal capability remains in the partner schema';
 end if;
 if exists(select 1 from public.partner_accounts where operating_model in ('SELF_SERVICE','HYBRID')) then
  raise exception 'Retired external partner operating model remains in institutional data';
 end if;
 if coalesce((select column_default from information_schema.columns where table_schema='public' and table_name='partner_accounts' and column_name='operating_model'),'') not like '%MANAGED%' then
  raise exception 'New institutional partners do not default to internal management';
 end if;
 if not exists(select 1 from pg_constraint where conrelid='public.partner_accounts'::regclass and conname='partner_accounts_operating_model_check') then
  raise exception 'Partner operating model constraint is missing';
 end if;
 if exists(select 1 from pg_constraint where conrelid='public.partner_accounts'::regclass and conname='partner_accounts_operating_model_check' and pg_get_constraintdef(oid) not like '%STRATEGIC%') then
  raise exception 'Partner operating model constraint no longer permits strategic relationships';
 end if;
 if exists(select 1 from pg_constraint where conrelid='public.partner_accounts'::regclass and conname='partner_accounts_operating_model_check' and (pg_get_constraintdef(oid) like '%SELF_SERVICE%' or pg_get_constraintdef(oid) like '%HYBRID%')) then
  raise exception 'Partner operating model constraint still permits retired external models';
 end if;
 begin
  insert into public.partner_accounts(id,name,operating_model)
  values('60000000-0000-4000-8000-000000000004','Legacy hybrid rejection','HYBRID');
  raise exception 'HYBRID partner operating model was accepted';
 exception when check_violation then
  null;
 end;
 if exists(select 1 from information_schema.columns where table_schema='private' and table_name='partner_access_grants' and column_name='token_hash') then
  raise exception 'Retired invitation token material remains stored';
 end if;
end
$partner_portal_retirement$;

-- Legacy role names remain accepted in historical membership rows but carry
-- no implicit privileges. System Admin is not a commercial settlement role.
do $legacy_role_permissions$
begin
 if exists(select 1 from public.platform_role_permissions where role in ('admin','operator','support')) then
  raise exception 'Legacy platform role still has implicit permissions';
 end if;
 if exists(select 1 from public.platform_role_permissions where role='system_admin' and permission='commercial.manage') then
  raise exception 'System Admin still has commercial settlement permission';
 end if;
end
$legacy_role_permissions$;

-- Partnerships Manager can manage partner records but cannot approve contracts,
-- activate exclusivity or settle commercial payments.
set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000002',false);
do $partner_manager_rbac$
declare v_result jsonb; v_service_entitlement uuid;
begin
 if not public.has_platform_permission('partners.manage')
   or not public.has_platform_permission('partners.contracts.manage')
   or not public.has_platform_permission('partners.exclusivity.manage')
   or not public.has_platform_permission('partners.campaigns.manage')
   or not public.has_platform_permission('partners.reports.manage') then
  raise exception 'Partnerships Manager is missing expected management permissions';
 end if;
 if public.has_platform_permission('partners.contracts.approve')
   or public.has_platform_permission('partners.exclusivity.approve')
   or public.has_platform_permission('commercial.manage') then
  raise exception 'Partnerships Manager received an approval or financial permission';
 end if;
 begin
  perform public.admin_partner_operational_reconciliation_f361();
  raise exception 'Partnerships Manager unexpectedly accessed financial reconciliation';
 exception when insufficient_privilege then
  null;
 end;

 insert into public.partner_accounts(id,name)
 values ('60000000-0000-4000-8000-000000000002','Entidade Interna de Teste');
 insert into public.partner_contracts(id,account_id,status,signed_document_path)
 values ('60000000-0000-4000-8000-000000000002','60000000-0000-4000-8000-000000000002','ACTIVE',
  '60000000-0000-4000-8000-000000000002/contracts/signed.pdf');

 -- Renewal must persist and append an audit event even though staff have read-only
 -- table access to the immutable operational audit ledger.
 perform public.admin_update_partner_contract_renewal_f363(
  '60000000-0000-4000-8000-000000000002','IN_PROGRESS',current_date+30,
  '40000000-0000-4000-8000-000000000002','Renovação em análise pelo gestor');
 if not exists(select 1 from public.partner_contracts
   where id='60000000-0000-4000-8000-000000000002'
     and renewal_status='IN_PROGRESS'
     and renewal_due_on=current_date+30
     and renewal_owner_user_id='40000000-0000-4000-8000-000000000002'
     and renewal_notes='Renovação em análise pelo gestor') then
  raise exception 'Partnerships Manager could not persist contract renewal';
 end if;
 if (select count(*) from public.partner_operational_audit
   where entity_type='CONTRACT' and entity_id='60000000-0000-4000-8000-000000000002'
     and action='CONTRACT_RENEWAL_UPDATED') <> 1 then
  raise exception 'Contract renewal did not append exactly one operational audit event';
 end if;

 -- The database, server action and form share the audit trigger's 500-character limit.
 begin
  perform public.admin_update_partner_contract_renewal_f363(
   '60000000-0000-4000-8000-000000000002','IN_PROGRESS',current_date+30,
   '40000000-0000-4000-8000-000000000002',repeat('x',501));
  raise exception 'Contract renewal accepted a reason longer than 500 characters';
 exception when sqlstate '22023' then
  if sqlerrm <> 'RENEWAL_REASON_REQUIRED' then raise; end if;
 end;

 -- Direct table writes remain forbidden; only the guarded RPC may append audit rows.
 begin
  insert into public.partner_operational_audit(
   account_id,entity_type,entity_id,action,actor_user_id,reason
  ) values(
   '60000000-0000-4000-8000-000000000002','CONTRACT',
   '60000000-0000-4000-8000-000000000002','DIRECT_WRITE_ATTEMPT',
   '40000000-0000-4000-8000-000000000002','Tentativa directa não autorizada');
  raise exception 'Partnerships Manager unexpectedly wrote directly to operational audit';
 exception when insufficient_privilege then
  null;
 end;

 v_result := public.admin_update_partner_account(
  '60000000-0000-4000-8000-000000000002','Entidade Interna Actualizada',
  null,null,null,null,null,null,'MANAGED','ACTIVE',null,null,
  'Actualização interna pelo Gestor de Parcerias');

 -- Partnerships Manager can maintain operational contacts and non-exclusive benefits.
 perform public.admin_create_partner_contact_f376(
  '60000000-0000-4000-8000-000000000002','Contacto de Teste','Gestor',
  'contacto@example.test',null,true,false,true
 );
 if not exists(select 1 from public.partner_contacts where account_id='60000000-0000-4000-8000-000000000002') then
  raise exception 'Partnerships Manager could not create an institutional contact';
 end if;
 insert into public.partner_entitlements(account_id,entitlement_type,status)
 values('60000000-0000-4000-8000-000000000002','SERVICE','ACTIVE')
 returning id into v_service_entitlement;
 perform public.admin_update_partner_entitlement_status(
  v_service_entitlement,'SUSPENDED','Suspensão operacional autorizada');
 if not exists(select 1 from public.partner_entitlements where id=v_service_entitlement and status='SUSPENDED') then
  raise exception 'Partnerships Manager could not transition a non-exclusive entitlement';
 end if;
 begin
  insert into public.partner_entitlements(account_id,entitlement_type,status,scope)
  values('60000000-0000-4000-8000-000000000002','EXCLUSIVITY','ACTIVE','manager-scope');
  raise exception 'Partnerships Manager unexpectedly activated exclusivity';
 exception when insufficient_privilege then
  null;
 end;

 -- Campaign creation and private document registration are internal backoffice actions.
 insert into public.partner_ad_campaigns(account_id)
 values('60000000-0000-4000-8000-000000000002');
 insert into storage.objects(bucket_id,name)
 values('partner-documents','60000000-0000-4000-8000-000000000002/general/general/test.pdf');
 insert into public.partner_documents(
  account_id,document_type,parent_type,parent_id,series_key,title,original_filename,
  storage_path,mime_type,size_bytes,sha256_hash,uploaded_by,version_number
 ) values(
  '60000000-0000-4000-8000-000000000002','OTHER','GENERAL',null,'GENERAL',
  'Documento de teste','test.pdf',
  '60000000-0000-4000-8000-000000000002/general/general/test.pdf',
  'application/pdf',128,repeat('a',64),'40000000-0000-4000-8000-000000000002',1
 );
 if not exists(select 1 from public.partner_documents where account_id='60000000-0000-4000-8000-000000000002') then
  raise exception 'Partnerships Manager could not register an institutional document';
 end if;
end
$partner_manager_rbac$;
reset role;

-- A normal authenticated user cannot use the contract renewal definer RPC.
set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000004',false);
do $renewal_denied$
begin
 begin
  perform public.admin_update_partner_contract_renewal_f363(
   '60000000-0000-4000-8000-000000000002','REVIEW_REQUIRED',null,null,
   'Tentativa sem permissão');
  raise exception 'Ordinary user unexpectedly changed contract renewal';
 exception when insufficient_privilege then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;
end
$renewal_denied$;
reset role;

-- An EXCLUSIVITY entitlement is created by the database fixture owner in a
-- suspended state, then exercised through the same RPC used by the backoffice.
insert into public.partner_entitlements(id,account_id,entitlement_type,status,scope)
values(
 '60000000-0000-4000-8000-000000000003',
 '60000000-0000-4000-8000-000000000002',
 'EXCLUSIVITY','SUSPENDED','sector-x'
);

set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000002',false);
do $manager_exclusivity_status_denied$
begin
 begin
  perform public.admin_update_partner_entitlement_status(
   '60000000-0000-4000-8000-000000000003','ACTIVE',
   'Tentativa de activação sem aprovação');
  raise exception 'Partnerships Manager unexpectedly activated exclusivity through the status RPC';
 exception when insufficient_privilege then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;
end
$manager_exclusivity_status_denied$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000001',false);
do $super_admin_exclusivity_status_allowed$
begin
 perform public.admin_update_partner_entitlement_status(
  '60000000-0000-4000-8000-000000000003','ACTIVE',
  'Aprovação de exclusividade pelo Super Admin');
end
$super_admin_exclusivity_status_allowed$;
reset role;

do $entitlement_status_audit$
begin
 if not exists(select 1 from public.partner_entitlements
   where id='60000000-0000-4000-8000-000000000003' and status='ACTIVE') then
  raise exception 'Super Admin exclusivity activation did not persist';
 end if;
 if (select count(*) from public.partner_relationship_audit
   where entity_type='PARTNER_ENTITLEMENT' and entity_id='60000000-0000-4000-8000-000000000003'
    and action='ENTITLEMENT_STATUS_UPDATED') <> 1 then
  raise exception 'Entitlement status transition was not audited exactly once';
 end if;
end
$entitlement_status_audit$;


-- Negative E2E for the internal Partner backoffice: read-only staff may inspect
-- institutional records across organisations, but cannot mutate them. A manager
-- may operate across accounts, while document ownership/path binding is enforced.
insert into public.partner_accounts(id,name,operating_model)
values ('60000000-0000-4000-8000-000000000003','Segunda Entidade de Teste','MANAGED')
on conflict (id) do nothing;

insert into storage.objects(bucket_id,name)
values
 ('partner-documents','60000000-0000-4000-8000-000000000003/general/general/viewer-test.pdf')
on conflict do nothing;

set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000002',false);
do $second_org_document$
begin
 insert into public.partner_documents(
  account_id,document_type,parent_type,series_key,title,original_filename,
  storage_path,mime_type,size_bytes,sha256_hash,uploaded_by
 ) values(
  '60000000-0000-4000-8000-000000000003','OTHER','GENERAL','GENERAL',
  'Documento da segunda entidade','viewer-test.pdf',
  '60000000-0000-4000-8000-000000000003/general/general/viewer-test.pdf',
  'application/pdf',128,repeat('b',64),
  '40000000-0000-4000-8000-000000000002'
 );
end
$second_org_document$;
reset role;

-- Intelligence Analyst has partners.view but not partners.manage: cross-account
-- reads are intentional for internal intelligence; writes must be denied.
set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000010',false);
do $partner_read_only_scope$
declare v_count integer; v_accounts integer; v_storage_objects integer;
begin
 if not public.has_platform_permission('partners.view')
   or public.has_platform_permission('partners.manage') then
  raise exception 'Intelligence Analyst permission fixture is incorrect';
 end if;
 select count(*) into v_accounts from public.partner_accounts
 where id in ('60000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000003');
 if v_accounts <> 2 then
  raise exception 'Read-only staff cannot inspect institutional Partner account records';
 end if;
 select count(*) into v_count from public.partner_documents
 where account_id in (
  '60000000-0000-4000-8000-000000000001',
  '60000000-0000-4000-8000-000000000003'
 );
 if v_count < 1 then
  raise exception 'Read-only staff cannot inspect the second institutional Partner record';
 end if;
 select count(*) into v_storage_objects from storage.objects
 where bucket_id='partner-documents'
   and name like '60000000-0000-4000-8000-000000000003/%';
 if v_storage_objects < 1 then
  raise exception 'Read-only staff cannot read Partner document objects in storage';
 end if;
 begin
  insert into public.partner_ad_campaigns(account_id)
  values('60000000-0000-4000-8000-000000000003');
  raise exception 'Read-only staff unexpectedly created a Partner campaign';
 exception when insufficient_privilege then
  null;
 end;
 begin
  insert into storage.objects(bucket_id,name)
  values('partner-documents','60000000-0000-4000-8000-000000000003/general/unauthorised.pdf');
  raise exception 'Read-only staff unexpectedly uploaded a Partner document';
 exception when insufficient_privilege then
  null;
 end;
end
$partner_read_only_scope$;
reset role;

-- Staff without Partner visibility must not enumerate institutional records.
set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000007',false);
do $partner_visibility_denied$
declare v_accounts integer; v_documents integer;
begin
 if public.has_platform_permission('partners.view') then
  raise exception 'Operations Manager unexpectedly has Partner visibility';
 end if;
 select count(*) into v_accounts from public.partner_accounts;
 select count(*) into v_documents from public.partner_documents;
 if v_accounts <> 0 or v_documents <> 0 then
  raise exception 'Staff without partners.view enumerated institutional Partner records';
 end if;
end
$partner_visibility_denied$;
reset role;

-- A Partnerships Manager is allowed to work across partner organisations, but
-- cannot bind a document to one account while storing it under another account's path.
set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000002',false);
do $partner_document_cross_account_guard$
declare v_before integer; v_after integer;
begin
 select count(*) into v_before from public.partner_documents;
 begin
  insert into public.partner_documents(
   account_id,document_type,parent_type,series_key,title,original_filename,
   storage_path,mime_type,size_bytes,sha256_hash,uploaded_by
  ) values(
   '60000000-0000-4000-8000-000000000001','OTHER','GENERAL','GENERAL',
   'Cross-account path rejection','rejected.pdf',
   '60000000-0000-4000-8000-000000000003/general/rejected.pdf',
   'application/pdf',128,repeat('c',64),
   '40000000-0000-4000-8000-000000000002'
  );
  raise exception 'Cross-account Partner document path unexpectedly succeeded';
 exception when check_violation then
  if sqlerrm <> 'DOCUMENT_PATH_ACCOUNT_MISMATCH' then raise; end if;
 end;
 select count(*) into v_after from public.partner_documents;
 if v_after <> v_before then
  raise exception 'Rejected cross-account document left a persisted record';
 end if;
end
$partner_document_cross_account_guard$;
reset role;


-- Assert the intended API boundary for every financial SECURITY DEFINER RPC:
-- authenticated callers may reach the guarded function; anonymous callers may not.
do $financial_rpc_grants$
declare
 v_signature text;
 v_oid oid;
begin
 foreach v_signature in array array[
  'public.admin_confirm_partner_bank_transfer(uuid,text)',
  'public.admin_issue_partner_invoice(uuid,uuid,uuid,uuid,text,numeric)',
  'public.admin_record_partner_bank_transfer(uuid,numeric,text,text,text,date,text,uuid,uuid,uuid,uuid)',
  'public.admin_cancel_partner_ad_campaign(uuid,text,text)'
 ] loop
  v_oid:=to_regprocedure(v_signature);
  if v_oid is null then
   raise exception 'Financial SECURITY DEFINER RPC is missing: %',v_signature;
  end if;
  if not has_function_privilege('authenticated',v_oid,'EXECUTE')
    or has_function_privilege('anon',v_oid,'EXECUTE') then
   raise exception 'Financial SECURITY DEFINER RPC grants are incorrect: %',v_signature;
  end if;
  if not (select prosecdef from pg_proc where oid=v_oid) then
   raise exception 'Financial administrative RPC lost SECURITY DEFINER: %',v_signature;
  end if;
  if not exists(
   select 1 from pg_proc p
   where p.oid=v_oid
     and p.proconfig @> array['search_path=pg_catalog, public, pg_temp']
  ) and not exists(
   select 1 from pg_proc p
   where p.oid=v_oid
     and p.proconfig @> array['search_path=public, pg_temp']
  ) then
   raise exception 'Financial administrative RPC has no approved fixed search_path: %',v_signature;
  end if;
 end loop;
end
$financial_rpc_grants$;

-- Financial and commercial administrative SECURITY DEFINER RPCs must reject
-- Partnerships Managers before reading or mutating payment, invoice or campaign
-- records. This role manages institutional Partner operations, not settlements.
set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000002',false);
do $partnership_manager_financial_denials$
declare
 v_payments_before integer;
 v_documents_before integer;
 v_adjustments_before integer;
 v_audit_before integer;
begin
 select count(*) into v_payments_before from public.financial_payments;
 select count(*) into v_documents_before from public.financial_documents;
 select count(*) into v_adjustments_before from public.partner_ad_payment_adjustments;
 select count(*) into v_audit_before from public.platform_staff_audit_log;

 begin
  perform public.admin_confirm_partner_bank_transfer('61000000-0000-4000-8000-000000000099'::uuid,null::text);
  raise exception 'Partnerships Manager unexpectedly confirmed a bank transfer';
 exception when raise_exception then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;

 begin
  perform public.admin_issue_partner_invoice(
   '60000000-0000-4000-8000-000000000001'::uuid,null::uuid,null::uuid,null::uuid,'DENIED-INV-001',100);
  raise exception 'Partnerships Manager unexpectedly issued a Partner invoice';
 exception when raise_exception then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;

 begin
  perform public.admin_record_partner_bank_transfer(
   '60000000-0000-4000-8000-000000000001'::uuid,100,'DENIED-REF-001',
   'Banco de Teste','Pagador de Teste',current_date,'proof',
   null::uuid,null::uuid,null::uuid,null::uuid);
  raise exception 'Partnerships Manager unexpectedly recorded a bank transfer';
 exception when raise_exception then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;

 begin
  perform public.admin_cancel_partner_ad_campaign(
   '61000000-0000-4000-8000-000000000099'::uuid,'Tentativa sem autorização',null::text);
  raise exception 'Partnerships Manager unexpectedly cancelled a paid campaign';
 exception when raise_exception then
  if sqlerrm <> 'FORBIDDEN' then raise; end if;
 end;

 if (select count(*) from public.financial_payments) <> v_payments_before
   or (select count(*) from public.financial_documents) <> v_documents_before
   or (select count(*) from public.partner_ad_payment_adjustments) <> v_adjustments_before
   or (select count(*) from public.platform_staff_audit_log) <> v_audit_before then
  raise exception 'Denied financial RPC attempt changed financial or governance records';
 end if;
end
$partnership_manager_financial_denials$;
reset role;

-- F3.35: exercise exclusivity scope/date semantics through the actual trigger.
do $exclusivity_semantics$
declare
  v_definition text := pg_get_functiondef('public.guard_partner_entitlement_exclusivity()'::regprocedure);
begin
  if position('pg_advisory_xact_lock' in v_definition)=0
     or position('PARTNER_EXCLUSIVITY_SCOPE_CONFLICT' in v_definition)=0
     or position('lower(btrim(new.scope))' in v_definition)=0 then
    raise exception 'Exclusivity trigger is missing normalised-scope locking/conflict protection';
  end if;
  if to_regclass('public.partner_entitlements_active_exclusivity_scope_idx') is null then
    raise exception 'Partner exclusivity lookup index is missing';
  end if;
  if not exists (
    select 1 from pg_trigger t
    join pg_class c on c.oid=t.tgrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='partner_entitlements'
      and t.tgname='partner_entitlements_exclusivity_guard'
      and not t.tgisinternal
  ) then
    raise exception 'Partner entitlement exclusivity trigger is not attached';
  end if;
end
$exclusivity_semantics$;

insert into public.partner_entitlements(
  id,account_id,entitlement_type,status,scope,starts_at,ends_at
) values (
  '61000000-0000-4000-8000-000000000001',
  '60000000-0000-4000-8000-000000000001',
  'EXCLUSIVITY','ACTIVE','Scope-CI-F335-Unique',
  '2030-01-01 00:00:00+02','2030-12-31 23:59:59+02'
);

do $exclusivity_overlap_denied$
begin
  begin
    insert into public.partner_entitlements(
      id,account_id,entitlement_type,status,scope,starts_at,ends_at
    ) values (
      '61000000-0000-4000-8000-000000000002',
      '60000000-0000-4000-8000-000000000002',
      'EXCLUSIVITY','ACTIVE',' scope-ci-f335-unique ',
      '2030-06-01 00:00:00+02','2031-06-01 00:00:00+02'
    );
    raise exception 'Overlapping exclusivity scope unexpectedly succeeded';
  exception when raise_exception then
    if sqlerrm <> 'PARTNER_EXCLUSIVITY_SCOPE_CONFLICT' then raise; end if;
  end;
end
$exclusivity_overlap_denied$;

insert into public.partner_entitlements(
  id,account_id,entitlement_type,status,scope,starts_at,ends_at
) values
 (
  '61000000-0000-4000-8000-000000000003',
  '60000000-0000-4000-8000-000000000001',
  'EXCLUSIVITY','ACTIVE','scope-ci-f335-unique',
  '2031-01-01 00:00:00+02','2031-12-31 23:59:59+02'
 ),
 (
  '61000000-0000-4000-8000-000000000004',
  '60000000-0000-4000-8000-000000000002',
  'EXCLUSIVITY','ACTIVE','scope-ci-f335-other',
  '2030-06-01 00:00:00+02','2031-06-01 00:00:00+02'
 ),
 (
  '61000000-0000-4000-8000-000000000005',
  '60000000-0000-4000-8000-000000000001',
  'EXCLUSIVITY','ACTIVE','scope-ci-f335-unique',
  '2030-06-01 00:00:00+02','2031-06-01 00:00:00+02'
 ),
 (
  '61000000-0000-4000-8000-000000000006',
  '60000000-0000-4000-8000-000000000002',
  'EXCLUSIVITY','SUSPENDED','scope-ci-f335-unique',
  '2030-06-01 00:00:00+02','2031-06-01 00:00:00+02'
 );

-- Satisfy the lifecycle trigger's mandatory reason before testing exclusivity conflict.
select set_config('app.partner_change_reason','CI exclusivity activation conflict test',false);

do $exclusivity_activation_denied$
begin
  begin
    update public.partner_entitlements
       set status='ACTIVE'
     where id='61000000-0000-4000-8000-000000000006';
    raise exception 'Conflicting exclusivity activation unexpectedly succeeded';
  exception when raise_exception then
    if sqlerrm <> 'PARTNER_EXCLUSIVITY_SCOPE_CONFLICT' then raise; end if;
  end;
end
$exclusivity_activation_denied$;

do $exclusivity_invalid_input$
begin
  begin
    insert into public.partner_entitlements(
      account_id,entitlement_type,status,scope,starts_at,ends_at
    ) values (
      '60000000-0000-4000-8000-000000000002',
      'EXCLUSIVITY','ACTIVE','invalid-dates',
      '2032-02-01 00:00:00+02','2032-01-01 00:00:00+02'
    );
    raise exception 'Invalid exclusivity interval unexpectedly succeeded';
  exception when raise_exception then
    if sqlerrm <> 'PARTNER_ENTITLEMENT_INVALID_DATES' then raise; end if;
  end;

  begin
    insert into public.partner_entitlements(
      account_id,entitlement_type,status,scope
    ) values (
      '60000000-0000-4000-8000-000000000002',
      'EXCLUSIVITY','ACTIVE','   '
    );
    raise exception 'Blank exclusivity scope unexpectedly succeeded';
  exception when raise_exception then
    if sqlerrm <> 'PARTNER_EXCLUSIVITY_SCOPE_REQUIRED' then raise; end if;
  end;
end
$exclusivity_invalid_input$;

do $exclusivity_persistence$
begin
  if (select count(*) from public.partner_entitlements
      where id in (
        '61000000-0000-4000-8000-000000000001',
        '61000000-0000-4000-8000-000000000003',
        '61000000-0000-4000-8000-000000000004',
        '61000000-0000-4000-8000-000000000005',
        '61000000-0000-4000-8000-000000000006'
      )) <> 5 then
    raise exception 'Permitted exclusivity boundary cases were not persisted';
  end if;
  if exists(select 1 from public.partner_entitlements
    where id='61000000-0000-4000-8000-000000000006' and status<>'SUSPENDED') then
    raise exception 'Rejected exclusivity activation left a status mutation';
  end if;
end
$exclusivity_persistence$;
