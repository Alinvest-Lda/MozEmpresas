-- Make listing and publication media private. Public access is granted only
-- through signed URLs issued for attachment rows whose parent is published.
-- Existing attachment and object tables were verified empty before this change.

update storage.buckets
set public = false
where id in ('publication-media','listing-media');

drop policy if exists "published listing attachments storage read" on storage.objects;
create policy "published listing attachments storage read"
on storage.objects
for select
to anon, authenticated
using (
  bucket_id = 'listing-media'
  and (
    -- Permit owners to inspect and compensate their own uploads before
    -- attachment metadata is committed; this is required for safe rollback.
    (storage.foldername(name))[1] = (select auth.uid())::text
    or exists (
    select 1
    from public.listing_attachments la
    join public.listings l on l.id = la.listing_id
    where la.storage_path = objects.name
      and (
        l.status = 'PUBLISHED'
        or l.owner_id = (select auth.uid())
        or exists (
          select 1 from public.business_members bm
          where bm.business_id = l.business_id
            and bm.user_id = (select auth.uid())
            and bm.role in ('owner','admin','operator')
        )
        or exists (
          select 1 from public.platform_members pm
          where pm.user_id = (select auth.uid())
            and pm.active = true
            and pm.role = 'super_admin'
        )
      )
    )
  )
);

drop policy if exists "published opportunity attachments storage read" on storage.objects;
create policy "published opportunity attachments storage read"
on storage.objects
for select
to anon, authenticated
using (
  bucket_id = 'publication-media'
  and (
    -- The uploader must be able to remove an object if metadata insertion
    -- fails; this path-scoped read does not grant access to another tenant.
    (storage.foldername(name))[1] = (select auth.uid())::text
    or exists (
    select 1
    from public.publication_attachments pa
    join public.opportunities o on o.id = pa.resource_id
    where pa.storage_path = objects.name
      and pa.resource_type = 'OPPORTUNITY'
      and (
        o.status = 'PUBLISHED'
        or o.owner_id = (select auth.uid())
        or (
          o.partner_account_id = (select public.current_partner_account_id())
          and (select public.current_partner_opportunity_role()) is not null
        )
        or (select public.is_super_admin())
      )
    )
  )
);
