-- B8-T15: close secondary-resource access paths for archived businesses.
-- Preserve historical reads for commercial/financial records, while disabling
-- new operational writes and private/public listing-media access after archival.

drop policy if exists "business managers add listing attachments" on public.listing_attachments;
create policy "business managers add listing attachments"
  on public.listing_attachments
  for insert
  to authenticated
  with check (
    exists (
      select 1 from public.listings l
      where l.id = listing_attachments.listing_id
        and (
          (l.business_id is null and l.owner_id = (select auth.uid()))
          or l.business_id in (select private.user_managed_business_ids())
        )
    )
  );

drop policy if exists "business managers delete listing attachments" on public.listing_attachments;
create policy "business managers delete listing attachments"
  on public.listing_attachments
  for delete
  to authenticated
  using (
    exists (
      select 1 from public.listings l
      where l.id = listing_attachments.listing_id
        and (
          (l.business_id is null and l.owner_id = (select auth.uid()))
          or l.business_id in (select private.user_managed_business_ids())
        )
    )
  );

drop policy if exists "listing attachments owner manager private read" on public.listing_attachments;
create policy "listing attachments owner manager private read"
  on public.listing_attachments
  for select
  to authenticated
  using (
    exists (
      select 1 from public.listings l
      where l.id = listing_attachments.listing_id
        and (
          (l.business_id is null and l.owner_id = (select auth.uid()))
          or l.business_id in (select private.user_managed_business_ids())
        )
    )
  );

drop policy if exists "listing attachments published public read" on public.listing_attachments;
create policy "listing attachments published public read"
  on public.listing_attachments
  for select
  to anon, authenticated
  using (
    exists (
      select 1 from public.listings l
      where l.id = listing_attachments.listing_id
        and l.status = 'PUBLISHED'
        and (
          l.business_id is null
          or exists (
            select 1 from public.businesses b
            where b.id = l.business_id and b.archived_at is null
          )
        )
    )
  );

drop policy if exists "listing media managers" on public.listing_media;
create policy "listing media managers"
  on public.listing_media
  for all
  to authenticated
  using (
    exists (
      select 1 from public.listings l
      where l.id = listing_media.listing_id
        and (
          (l.business_id is null and l.owner_id = (select auth.uid()))
          or l.business_id in (select private.user_managed_business_ids())
        )
    )
  )
  with check (
    exists (
      select 1 from public.listings l
      where l.id = listing_media.listing_id
        and (
          (l.business_id is null and l.owner_id = (select auth.uid()))
          or l.business_id in (select private.user_managed_business_ids())
        )
    )
  );

drop policy if exists "listing media readable" on public.listing_media;
create policy "listing media readable"
  on public.listing_media
  for select
  to anon, authenticated
  using (
    exists (
      select 1 from public.listings l
      where l.id = listing_media.listing_id
        and l.status = 'PUBLISHED'
        and (
          l.business_id is null
          or exists (
            select 1 from public.businesses b
            where b.id = l.business_id and b.archived_at is null
          )
        )
    )
  );

-- Buyer-interest records remain readable as business history, but an archived
-- business cannot create new lead activity or erase existing lead records.
drop policy if exists "buyer interests managers insert" on public.business_buyer_interests;
create policy "buyer interests managers insert"
  on public.business_buyer_interests
  for insert
  to authenticated
  with check (
    exists (
      select 1 from public.businesses b
      where b.id = business_buyer_interests.business_id
        and b.archived_at is null
        and (
          b.owner_id = (select auth.uid())
          or exists (
            select 1 from public.business_members bm
            where bm.business_id = b.id
              and bm.user_id = (select auth.uid())
              and bm.role in ('owner','admin','operator')
          )
        )
    )
  );

drop policy if exists "buyer interests managers delete" on public.business_buyer_interests;
create policy "buyer interests managers delete"
  on public.business_buyer_interests
  for delete
  to authenticated
  using (
    exists (
      select 1 from public.businesses b
      where b.id = business_buyer_interests.business_id
        and b.archived_at is null
        and (
          b.owner_id = (select auth.uid())
          or exists (
            select 1 from public.business_members bm
            where bm.business_id = b.id
              and bm.user_id = (select auth.uid())
              and bm.role in ('owner','admin','operator')
          )
        )
    )
  );

-- Historical partner relationships remain readable. Mutations require both
-- businesses to be active, preventing an active business from linking to an
-- archived counterpart.
drop policy if exists "partner relationships managers write" on public.business_partner_relationships;
create policy "partner relationships managers write"
  on public.business_partner_relationships
  for all
  to authenticated
  using (
    exists (
      select 1 from public.businesses b
      where b.id = business_partner_relationships.business_id
        and b.archived_at is null
        and (
          b.owner_id = (select auth.uid())
          or b.id in (select private.user_managed_business_ids())
        )
    )
    and exists (
      select 1 from public.businesses partner
      where partner.id = business_partner_relationships.partner_business_id
        and partner.archived_at is null
    )
  )
  with check (
    exists (
      select 1 from public.businesses b
      where b.id = business_partner_relationships.business_id
        and b.archived_at is null
        and (
          b.owner_id = (select auth.uid())
          or b.id in (select private.user_managed_business_ids())
        )
    )
    and exists (
      select 1 from public.businesses partner
      where partner.id = business_partner_relationships.partner_business_id
        and partner.archived_at is null
    )
  );

-- Promotion target history remains readable, but target changes cannot be
-- attached to a promotion belonging to an archived business.
drop policy if exists "business managers create promotion targets" on public.business_promotion_targets;
create policy "business managers create promotion targets"
  on public.business_promotion_targets
  for insert
  to authenticated
  with check (
    exists (
      select 1
      from public.business_promotions bp
      join public.businesses b on b.id = bp.business_id
      where bp.id = business_promotion_targets.promotion_id
        and b.archived_at is null
        and (
          b.owner_id = (select auth.uid())
          or exists (
            select 1 from public.business_members bm
            where bm.business_id = b.id
              and bm.user_id = (select auth.uid())
              and bm.role in ('owner','admin','operator')
          )
        )
    )
  );

-- A business may retain access to its existing service-request history after
-- archival, but cannot submit new requests against its archived profile.
drop policy if exists "service requests requester create" on public.service_requests;
create policy "service requests requester create"
  on public.service_requests
  for insert
  to authenticated
  with check (
    requester_user_id = (select auth.uid())
    and (
      requester_business_id is null
      or exists (
        select 1 from public.businesses b
        where b.id = service_requests.requester_business_id
          and b.archived_at is null
          and b.owner_id = (select auth.uid())
      )
      or exists (
        select 1
        from public.business_members bm
        join public.businesses b on b.id = bm.business_id
        where bm.business_id = service_requests.requester_business_id
          and bm.user_id = (select auth.uid())
          and bm.role in ('owner','admin','operator')
          and b.archived_at is null
      )
    )
  );

-- Retain the owner-prefix upload/cleanup path, but require an active business
-- for public, owner and manager access to metadata-linked listing objects.
-- Public policy is deliberately independent of private manager helpers so
-- anonymous callers never need EXECUTE on private.user_managed_business_ids().
alter policy "published listing attachments storage read"
on storage.objects
using (
  bucket_id = 'listing-media'
  and exists (
    select 1
    from public.listing_attachments la
    join public.listings l on l.id = la.listing_id
    where la.storage_path = objects.name
      and l.status = 'PUBLISHED'
      and (
        l.business_id is null
        or exists (
          select 1 from public.businesses b
          where b.id = l.business_id and b.archived_at is null
        )
      )
  )
);

drop policy if exists "listing attachments manager storage read" on storage.objects;
create policy "listing attachments manager storage read"
on storage.objects
for select to authenticated
using (
  bucket_id = 'listing-media'
  and exists (
    select 1
    from public.listing_attachments la
    join public.listings l on l.id = la.listing_id
    where la.storage_path = objects.name
      and (
        (l.business_id is null and l.owner_id = (select auth.uid()))
        or l.business_id in (select private.user_managed_business_ids())
        or exists (
          select 1 from public.platform_members pm
          where pm.user_id = (select auth.uid())
            and pm.active = true
            and pm.role = 'super_admin'
        )
      )
  )
);

drop policy if exists "listing attachments uploader storage read" on storage.objects;
create policy "listing attachments uploader storage read"
on storage.objects
for select to authenticated
using (
  bucket_id = 'listing-media'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);
