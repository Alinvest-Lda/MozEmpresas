-- B8 T10: keep service subscription reads tenant-scoped and limit
-- platform-wide visibility to active Super Admins only.
drop policy if exists "service subscriptions owner read" on public.platform_service_subscriptions;

create policy "service subscriptions owner read"
  on public.platform_service_subscriptions
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.businesses b
      where b.id = platform_service_subscriptions.business_id
        and b.owner_id = (select auth.uid())
    )
    or exists (
      select 1
      from public.business_members bm
      where bm.business_id = platform_service_subscriptions.business_id
        and bm.user_id = (select auth.uid())
        and bm.role = any (array['owner','admin','operator']::text[])
    )
    or public.is_super_admin()
  );
