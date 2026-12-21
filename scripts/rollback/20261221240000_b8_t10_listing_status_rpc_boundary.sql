-- Rollback for 20261221240000_b8_t10_listing_status_rpc_boundary.sql.
-- Run only after confirming the forward migration was applied and that
-- owner_change_listing_status_f375 did not exist before this release.
begin;

drop policy if exists "business managers update listings" on public.listings;
create policy "business managers update listings"
on public.listings for update to authenticated
using (
  (owner_id = (select auth.uid()))
  or (business_id in (select private.user_managed_business_ids()))
)
with check (
  (business_id is null)
  or (business_id in (select private.user_managed_business_ids()))
);

revoke update (title, description, type, business_id, category_id, location, price, currency, slug, updated_at)
  on public.listings from authenticated;
grant update on public.listings to authenticated;

drop function if exists public.owner_change_listing_status_f375(uuid, public.listing_status);

commit;
