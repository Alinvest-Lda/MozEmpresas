-- B8-T09: prevent direct PostgREST RPC calls from bypassing the IP-limited
-- /api/ads/decision boundary. The server verifies the caller session and passes
-- only the verified auth user id to these service-role-only RPCs.
revoke all on function public.get_ad_decision(text,uuid,text,text,jsonb) from public, anon, authenticated;
grant execute on function public.get_ad_decision(text,uuid,text,text,jsonb) to service_role;

revoke all on function public.record_ad_interest(text,uuid,text[],jsonb) from public, anon, authenticated;
grant execute on function public.record_ad_interest(text,uuid,text[],jsonb) to service_role;

-- The public slot catalogue is intentionally read-only and remains public.
-- Delivery-event writes already remain behind the server-side service role.
