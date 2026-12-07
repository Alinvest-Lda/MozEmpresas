-- The buyer-interest form permits optional category/location/type fields.
-- A normal UNIQUE index treats NULL values as distinct, so repeated partial
-- interests could create duplicates. Make the existing identity key truly
-- idempotent without requiring client UPDATE/UPSERT privileges.
drop index if exists public.business_buyer_interests_business_id_category_id_location_l_key;

create unique index business_buyer_interests_identity_nulls_not_distinct
  on public.business_buyer_interests (business_id, category_id, location, listing_type)
  nulls not distinct;
