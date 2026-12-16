-- B8-T09: public advertising requests must pass through the bounded HTTP
-- endpoint. Direct PostgREST INSERT bypasses its shared rate limiter and
-- request validation, so only the server-side service role may create rows.
drop policy if exists "public can request advertising" on public.advertising_requests;
drop policy if exists advertising_requests_public_insert on public.advertising_requests;
revoke insert on public.advertising_requests from public, anon, authenticated;
grant insert on public.advertising_requests to service_role;
