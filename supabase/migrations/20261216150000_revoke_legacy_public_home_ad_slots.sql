-- The public homepage now requests ads through the rate-limited
-- /api/ads/decision endpoint. This legacy RPC is not used by the application.
-- Keep it server-only to avoid exposing a SECURITY DEFINER read surface.
revoke all on function public.home_ad_slots() from public, anon, authenticated;
grant execute on function public.home_ad_slots() to service_role;
