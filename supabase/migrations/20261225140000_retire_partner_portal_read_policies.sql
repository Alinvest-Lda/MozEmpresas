-- Remove read paths belonging to the retired external Partner portal.
-- Internal staff retain read access through the explicit partners.view permission.
drop policy if exists "partner accounts read own ad campaigns" on public.partner_ad_campaigns;
drop policy if exists "partner accounts read own ad targets" on public.partner_ad_targets;
drop policy if exists "partner accounts read own entitlements" on public.partner_entitlements;
drop policy if exists "partner members read own ad payment adjustments" on public.partner_ad_payment_adjustments;
drop policy if exists partner_ad_campaign_status_events_read_scope on public.partner_ad_campaign_status_events;
drop policy if exists "partner ad payment order superadmin read" on public.partner_ad_payment_orders;

create policy partner_ad_targets_backoffice_read
  on public.partner_ad_targets for select to authenticated
  using (public.has_platform_permission('partners.view'));

create policy partner_ad_campaign_status_events_backoffice_read
  on public.partner_ad_campaign_status_events for select to authenticated
  using (public.has_platform_permission('partners.view'));

create policy partner_ad_payment_adjustments_backoffice_read
  on public.partner_ad_payment_adjustments for select to authenticated
  using (public.has_platform_permission('partners.view'));

create policy partner_ad_payment_orders_backoffice_read
  on public.partner_ad_payment_orders for select to authenticated
  using (public.has_platform_permission('partners.view'));
