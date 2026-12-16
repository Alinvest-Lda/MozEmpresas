do $$
declare
  v_decision regprocedure := 'public.get_ad_decision(text,uuid,text,text,jsonb)'::regprocedure;
  v_interest regprocedure := 'public.record_ad_interest(text,uuid,text[],jsonb)'::regprocedure;
begin
  if has_function_privilege('anon', v_decision, 'execute')
     or has_function_privilege('authenticated', v_decision, 'execute') then
    raise exception 'get_ad_decision remains callable by public client roles';
  end if;
  if not has_function_privilege('service_role', v_decision, 'execute') then
    raise exception 'service_role cannot execute get_ad_decision';
  end if;
  if has_function_privilege('anon', v_interest, 'execute')
     or has_function_privilege('authenticated', v_interest, 'execute') then
    raise exception 'record_ad_interest remains callable by public client roles';
  end if;
  if not has_function_privilege('service_role', v_interest, 'execute') then
    raise exception 'service_role cannot execute record_ad_interest';
  end if;
end;
$$;
