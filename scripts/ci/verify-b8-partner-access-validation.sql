do $verify$
begin
  if has_function_privilege('public','public.partner_access_validate(text)','EXECUTE')
     or has_function_privilege('anon','public.partner_access_validate(text)','EXECUTE')
     or has_function_privilege('authenticated','public.partner_access_validate(text)','EXECUTE') then
    raise exception 'Partner token validation must not be directly executable by public client roles';
  end if;
  if not has_function_privilege('service_role','public.partner_access_validate(text)','EXECUTE') then
    raise exception 'Server service role must retain partner token validation access';
  end if;
  if not exists(select 1 from public.partner_access_validate(repeat('a',64)) where email='invitee@example.org') then
    raise exception 'Server-side partner token validation must preserve the valid invite flow';
  end if;
  if exists(select 1 from public.partner_access_validate(repeat('b',64))) then
    raise exception 'Unknown partner token must not validate';
  end if;
end;
$verify$;
