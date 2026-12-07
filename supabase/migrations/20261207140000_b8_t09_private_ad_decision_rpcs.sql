-- B8-T09: prevent direct PostgREST RPC calls from bypassing the IP-limited
-- /api/ads/decision boundary. The route validates the user session and supplies
-- only the verified auth user id to the service-role-only wrappers.
revoke all on function public.get_ad_decision(text,uuid,text,text,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.record_ad_interest(text,uuid,text[],jsonb) from public, anon, authenticated, service_role;

-- The existing SECURITY DEFINER routines derive the user identity from auth.uid().
-- Restore that verified identity inside a transaction-local claim before calling
-- them; p_user_id can only be supplied by the server route after auth.getUser().
create or replace function public.get_ad_decision_server(
  p_visitor_key text,p_user_id uuid,p_surface text,p_slot text,p_context jsonb
) returns table(
  campaign_source text,campaign_id uuid,title text,headline text,body text,
  image_url text,target_url text,cta_label text,alt_text text,creative_type text,score numeric
)
language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $function$
begin
  perform set_config('request.jwt.claim.sub',coalesce(p_user_id::text,''),true);
  return query select * from public.get_ad_decision(
    p_visitor_key,p_user_id,p_surface,p_slot,p_context
  );
end;
$function$;

create or replace function public.record_ad_interest_server(
  p_visitor_key text,p_user_id uuid,p_interests text[],p_context jsonb
) returns void
language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp
as $function$
begin
  perform set_config('request.jwt.claim.sub',coalesce(p_user_id::text,''),true);
  perform public.record_ad_interest(p_visitor_key,p_user_id,p_interests,p_context);
end;
$function$;

revoke all on function public.get_ad_decision_server(text,uuid,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.get_ad_decision_server(text,uuid,text,text,jsonb) to service_role;
revoke all on function public.record_ad_interest_server(text,uuid,text[],jsonb) from public,anon,authenticated;
grant execute on function public.record_ad_interest_server(text,uuid,text[],jsonb) to service_role;

-- The public slot catalogue is intentionally read-only and remains public.
-- Delivery-event writes already remain behind the server-side service role.

-- Trigger functions are invoked by their attached triggers; API roles do not
-- need EXECUTE privileges to cause normal table operations to fire them.
revoke all on function public.partner_relationship_action_history_immutable_f365() from public, anon, authenticated, service_role;
revoke all on function public.prevent_partner_ad_adjustment_mutation() from public, anon, authenticated, service_role;
revoke all on function public.prevent_platform_service_adjustment_mutation() from public, anon, authenticated, service_role;
revoke all on function public.validate_ad_delivery_campaign_reference() from public, anon, authenticated, service_role;
