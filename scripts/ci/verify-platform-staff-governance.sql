-- Verify platform staff directory, guarded transitions, session revocation and audit.
do $grants$
begin
 if not has_function_privilege('authenticated','public.admin_set_platform_staff_active(uuid,boolean,text)','EXECUTE')
   or not has_function_privilege('authenticated','public.admin_list_platform_staff_governance()','EXECUTE') then
   raise exception 'Authenticated role lacks expected RPC execute grant';
 end if;
 if has_function_privilege('anon','public.admin_set_platform_staff_active(uuid,boolean,text)','EXECUTE')
   or has_function_privilege('anon','public.admin_list_platform_staff_governance()','EXECUTE') then
   raise exception 'Anonymous role can execute staff governance RPC';
 end if;
 if not (select relrowsecurity from pg_class where oid='public.platform_staff_audit_log'::regclass) then
   raise exception 'Staff audit log RLS is not enabled';
 end if;
end
$grants$;

set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000001',false);
do $authorized$
declare v_result jsonb; v_count integer;
begin
 select count(*) into v_count from public.admin_list_platform_staff_governance();
 if v_count <> 3 then raise exception 'Directory did not include active and inactive staff'; end if;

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
reset role;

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

