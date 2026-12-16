do $$
declare
  v_fn regprocedure := 'public.home_ad_slots()'::regprocedure;
begin
  if has_function_privilege('public', v_fn, 'execute')
     or has_function_privilege('anon', v_fn, 'execute')
     or has_function_privilege('authenticated', v_fn, 'execute') then
    raise exception 'legacy home_ad_slots must not be executable by client roles';
  end if;
  if not has_function_privilege('service_role', v_fn, 'execute') then
    raise exception 'service_role must retain access to home_ad_slots';
  end if;
end;
$$;
