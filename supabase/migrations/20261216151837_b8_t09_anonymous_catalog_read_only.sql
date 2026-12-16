-- Public catalogues and directory data are read-only for anonymous API roles.
-- Their anonymous table DML grants were broader than the available RLS policies.
revoke insert, update, delete, truncate, trigger, references
  on table
    public.business_categories,
    public.listing_categories,
    public.platform_services,
    public.businesses,
    public.listings,
    public.listing_media
  from public, anon;

-- Advertising requests are accepted only through the rate-limited server API.
drop policy if exists advertising_requests_public_insert on public.advertising_requests;
revoke insert, update, delete, truncate, trigger, references
  on table public.advertising_requests
  from public, anon, authenticated;
