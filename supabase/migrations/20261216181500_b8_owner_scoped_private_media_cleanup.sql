-- Allow an authenticated uploader to read and remove only objects under
-- their own UUID prefix before attachment metadata has been committed.
-- This closes the compensation gap without widening cross-tenant access.
-- The base private-media migration is already present in production history;
-- keep it immutable and apply this as a forward-only policy update.

alter policy "published listing attachments storage read"
on storage.objects
using (
  bucket_id = 'listing-media'
  and (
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

alter policy "published opportunity attachments storage read"
on storage.objects
using (
  bucket_id = 'publication-media'
  and (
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
