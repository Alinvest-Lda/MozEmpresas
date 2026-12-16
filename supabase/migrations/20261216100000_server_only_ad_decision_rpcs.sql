-- Keep ad decision and visitor-interest RPCs server-only.
-- Public ad delivery remains available through the rate-limited Next.js API route.
revoke all on function public.record_ad_interest(text, uuid, text[], jsonb)
  from public, anon, authenticated;
revoke all on function public.get_ad_decision(text, uuid, text, text, jsonb)
  from public, anon, authenticated;

grant execute on function public.record_ad_interest(text, uuid, text[], jsonb)
  to service_role;
grant execute on function public.get_ad_decision(text, uuid, text, text, jsonb)
  to service_role;
