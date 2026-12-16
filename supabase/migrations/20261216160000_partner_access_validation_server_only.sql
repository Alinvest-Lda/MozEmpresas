-- Partner invite validation is performed only inside a server action.
-- The token is never sent to PostgREST; only its SHA-256 digest is sent to the
-- service-role RPC from a server-only module.
revoke all on function public.partner_access_validate(text)
  from public, anon, authenticated;
grant execute on function public.partner_access_validate(text)
  to service_role;
