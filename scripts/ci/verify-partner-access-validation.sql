do $$
declare
  v_fn regprocedure := 'public.partner_access_validate(text)'::regprocedure;
  v_email text;
  v_status text;
begin
  if has_function_privilege('public', v_fn, 'execute') then
    raise exception 'partner_access_validate must not be executable by PUBLIC';
  end if;
  if has_function_privilege('anon', v_fn, 'execute')
     or has_function_privilege('authenticated', v_fn, 'execute') then
    raise exception 'partner_access_validate must be server-only';
  end if;
  if not has_function_privilege('service_role', v_fn, 'execute') then
    raise exception 'partner_access_validate must be available to the trusted server';
  end if;

  insert into private.partner_access_grants(email,token_hash,expires_at,status,created_by)
  values
    ('valid@example.test', repeat('a',64), now()+interval '1 day','PENDING',gen_random_uuid()),
    ('expired@example.test', repeat('b',64), now()-interval '1 day','PENDING',gen_random_uuid()),
    ('claimed@example.test', repeat('c',64), now()+interval '1 day','CLAIMED',gen_random_uuid());

  select email into v_email from public.partner_access_validate(repeat('a',64));
  if v_email is distinct from 'valid@example.test' then
    raise exception 'valid pending invite did not resolve';
  end if;

  if exists(select 1 from public.partner_access_validate(repeat('b',64))) then
    raise exception 'expired invite must not resolve';
  end if;
  select status into v_status from private.partner_access_grants where token_hash=repeat('b',64);
  if v_status is distinct from 'EXPIRED' then
    raise exception 'expired invite was not transitioned to EXPIRED';
  end if;

  if exists(select 1 from public.partner_access_validate(repeat('c',64))) then
    raise exception 'claimed invite must not resolve';
  end if;
  if exists(select 1 from public.partner_access_validate('invalid-token')) then
    raise exception 'malformed token must not resolve';
  end if;
end;
$$;
