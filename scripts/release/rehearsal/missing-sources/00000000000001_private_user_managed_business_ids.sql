-- Recorded in production as fix_business_rls_recursion_and_listing_access_live.
-- The October snapshot only covers public, but its policies call this function.
create or replace function private.user_managed_business_ids()
returns setof uuid language sql stable security definer set search_path = '' as $$
  select b.id from public.businesses b where b.owner_id = (select auth.uid())
  union
  select bm.business_id from public.business_members bm
  where bm.user_id = (select auth.uid()) and bm.role in ('owner','admin','operator')
$$;
revoke all on function private.user_managed_business_ids() from public;
grant execute on function private.user_managed_business_ids() to authenticated;
