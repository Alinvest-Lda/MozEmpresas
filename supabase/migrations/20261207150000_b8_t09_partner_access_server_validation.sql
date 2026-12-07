-- B8-T09: partner invite validation is a server-mediated operation.
-- The activation page and server action apply trusted-proxy IP throttling and
-- call this RPC with the server-only service-role client.
revoke all on function public.partner_access_validate(text) from public, anon, authenticated;
grant execute on function public.partner_access_validate(text) to service_role;
