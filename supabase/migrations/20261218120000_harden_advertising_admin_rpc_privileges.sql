-- Restrict execution of privileged advertising settlement and refund RPCs.
-- Both functions perform administrative state transitions and must never be callable by anon/public.
alter function public.admin_cancel_partner_ad_campaign(uuid,text,text)
  set search_path = pg_catalog, public, pg_temp;
revoke all on function public.admin_cancel_partner_ad_campaign(uuid,text,text) from public, anon;
grant execute on function public.admin_cancel_partner_ad_campaign(uuid,text,text) to authenticated;

alter function public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric)
  set search_path = pg_catalog, public, pg_temp;
revoke all on function public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric) from public, anon;
grant execute on function public.admin_update_advertising_status(text,uuid,text,text,text,text,numeric) to authenticated;
