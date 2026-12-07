do $verify$
begin
  if has_function_privilege('anon','public.get_ad_decision(text,uuid,text,text,jsonb)','EXECUTE')
    or has_function_privilege('authenticated','public.get_ad_decision(text,uuid,text,text,jsonb)','EXECUTE')
    or has_function_privilege('service_role','public.get_ad_decision(text,uuid,text,text,jsonb)','EXECUTE') then
    raise exception 'Direct get_ad_decision execution remains granted';
  end if;
  if has_function_privilege('anon','public.record_ad_interest(text,uuid,text[],jsonb)','EXECUTE')
    or has_function_privilege('authenticated','public.record_ad_interest(text,uuid,text[],jsonb)','EXECUTE')
    or has_function_privilege('service_role','public.record_ad_interest(text,uuid,text[],jsonb)','EXECUTE') then
    raise exception 'Direct record_ad_interest execution remains granted';
  end if;
  if has_function_privilege('anon','public.get_ad_decision_server(text,uuid,text,text,jsonb)','EXECUTE')
    or has_function_privilege('authenticated','public.get_ad_decision_server(text,uuid,text,text,jsonb)','EXECUTE')
    or not has_function_privilege('service_role','public.get_ad_decision_server(text,uuid,text,text,jsonb)','EXECUTE') then
    raise exception 'get_ad_decision_server grants are incorrect';
  end if;
  if has_function_privilege('anon','public.record_ad_interest_server(text,uuid,text[],jsonb)','EXECUTE')
    or has_function_privilege('authenticated','public.record_ad_interest_server(text,uuid,text[],jsonb)','EXECUTE')
    or not has_function_privilege('service_role','public.record_ad_interest_server(text,uuid,text[],jsonb)','EXECUTE') then
    raise exception 'record_ad_interest_server grants are incorrect';
  end if;
  if exists(
    select 1 from pg_proc p
    cross join lateral aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
    where p.oid in (
      'public.get_ad_decision(text,uuid,text,text,jsonb)'::regprocedure,
      'public.record_ad_interest(text,uuid,text[],jsonb)'::regprocedure,
      'public.get_ad_decision_server(text,uuid,text,text,jsonb)'::regprocedure,
      'public.record_ad_interest_server(text,uuid,text[],jsonb)'::regprocedure
    ) and a.grantee=0 and a.privilege_type='EXECUTE'
  ) then raise exception 'PUBLIC still has EXECUTE on an advertising RPC'; end if;
end;$verify$;

set role service_role;
select public.record_ad_interest_server(
  'visitor-key-1234567890','00000000-0000-4000-8000-000000000123'::uuid,array['business'],'{}'::jsonb
);
select * from public.get_ad_decision_server(
  'visitor-key-1234567890','00000000-0000-4000-8000-000000000123'::uuid,'DIRECTORY','BILLBOARD','{}'::jsonb
);
reset role;

do $identity$
begin
  if (select count(*) from public.ad_rpc_identity_probe) <> 2 then
    raise exception 'Expected both wrapped RPCs to execute';
  end if;
  if exists(select 1 from public.ad_rpc_identity_probe where user_id is distinct from '00000000-0000-4000-8000-000000000123'::uuid) then
    raise exception 'Verified user identity was not propagated into internal advertising RPCs';
  end if;
end;$identity$;

do $trigger_grants$
begin
  if has_function_privilege('anon','public.partner_relationship_action_history_immutable_f365()','EXECUTE')
    or has_function_privilege('authenticated','public.partner_relationship_action_history_immutable_f365()','EXECUTE')
    or has_function_privilege('service_role','public.partner_relationship_action_history_immutable_f365()','EXECUTE')
    or has_function_privilege('anon','public.prevent_partner_ad_adjustment_mutation()','EXECUTE')
    or has_function_privilege('authenticated','public.prevent_partner_ad_adjustment_mutation()','EXECUTE')
    or has_function_privilege('service_role','public.prevent_partner_ad_adjustment_mutation()','EXECUTE')
    or has_function_privilege('anon','public.prevent_platform_service_adjustment_mutation()','EXECUTE')
    or has_function_privilege('authenticated','public.prevent_platform_service_adjustment_mutation()','EXECUTE')
    or has_function_privilege('service_role','public.prevent_platform_service_adjustment_mutation()','EXECUTE')
    or has_function_privilege('anon','public.validate_ad_delivery_campaign_reference()','EXECUTE')
    or has_function_privilege('authenticated','public.validate_ad_delivery_campaign_reference()','EXECUTE')
    or has_function_privilege('service_role','public.validate_ad_delivery_campaign_reference()','EXECUTE') then
    raise exception 'Trigger-only functions retain direct API-role EXECUTE grants';
  end if;
end;$trigger_grants$;
