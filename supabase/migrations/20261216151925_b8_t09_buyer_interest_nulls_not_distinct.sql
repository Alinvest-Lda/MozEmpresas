-- The buyer-interest form permits optional category/location/type fields.
-- A normal UNIQUE constraint treats NULL values as distinct, so repeated
-- partial interests could create duplicates. Replace the constraint with a
-- NULLS NOT DISTINCT identity while keeping the same column-level conflict key.
alter table public.business_buyer_interests
  drop constraint if exists business_buyer_interests_business_id_category_id_location_l_key;

alter table public.business_buyer_interests
  add constraint business_buyer_interests_identity_nulls_not_distinct
  unique nulls not distinct (business_id, category_id, location, listing_type);
