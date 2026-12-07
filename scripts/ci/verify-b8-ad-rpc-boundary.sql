do $verify$
begin
  if has_function_privilege('anon','public.get_ad_decision(text,uuid,text,text,jsonb)','EXECUTE')
    or has_function_privilege('authenticated','public.get_ad_decision(text,uuid,text,text,jsonb)','EXECUTE') then
    raise exception 'Public roles can still execute get_ad_decision';
  end if;
  if not has_function_privilege('service_role','public.get_ad_decision(text,uuid,text,text,jsonb)','EXECUTE') then
    raise exception 'service_role cannot execute get_ad_decision';
  end if;
  if has_function_privilege('anon','public.record_ad_interest(text,uuid,text[],jsonb)','EXECUTE')
    or has_function_privilege('authenticated','public.record_ad_interest(text,uuid,text[],jsonb)','EXECUTE') then
    raise exception 'Public roles can still execute record_ad_interest';
  end if;
  if not has_function_privilege('service_role','public.record_ad_interest(text,uuid,text[],jsonb)','EXECUTE') then
    raise exception 'service_role cannot execute record_ad_interest';
  end if;
  if exists(
    select 1 from pg_proc p
    cross join lateral aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
    where p.oid in (
      'public.get_ad_decision(text,uuid,text,text,jsonb)'::regprocedure,
      'public.record_ad_interest(text,uuid,text[],jsonb)'::regprocedure
    ) and a.grantee=0 and a.privilege_type='EXECUTE'
  ) then raise exception 'PUBLIC still has EXECUTE on an advertising decision RPC'; end if;
end;$verify$;
