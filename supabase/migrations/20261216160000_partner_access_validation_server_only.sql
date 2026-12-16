create or replace function public.partner_access_validate(p_token_hash text)
returns table(email text, expires_at timestamptz)
language plpgsql
security definer
set search_path to public, private, pg_temp
as $function$
begin
  if p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$' then
    return;
  end if;

  update private.partner_access_grants as g
  set status = 'EXPIRED'
  where g.token_hash = p_token_hash
    and g.status = 'PENDING'
    and g.expires_at <= now();

  return query
  select g.email, g.expires_at
  from private.partner_access_grants as g
  where g.token_hash = p_token_hash
    and g.status = 'PENDING'
    and g.expires_at > now();
end;
$function$;

-- Partner invite validation is performed only inside a server action.
-- The token is never sent to PostgREST; only its SHA-256 digest is sent to the
-- service-role RPC from a server-only module.
revoke all on function public.partner_access_validate(text)
  from public, anon, authenticated;
grant execute on function public.partner_access_validate(text)
  to service_role;
