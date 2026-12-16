do $$
begin
  if has_table_privilege('anon', 'public.advertising_requests', 'select') then
    raise exception 'anon must not read advertising requests directly';
  end if;
  if has_table_privilege('authenticated', 'public.advertising_requests', 'select') then
    raise exception 'authenticated must not read advertising requests directly';
  end if;
  if not has_table_privilege('service_role', 'public.advertising_requests', 'select') then
    raise exception 'trusted service role must retain advertising request access';
  end if;
end;
$$;
