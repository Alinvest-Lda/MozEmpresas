-- B8: allow active Super Admins to inspect private media metadata and parent
-- records. The Storage policies already include this role, but their EXISTS
-- joins are subject to the parent tables' RLS and were therefore incomplete.
create policy "active super admins read all listings"
  on public.listings
  for select
  to authenticated
  using ((select public.is_super_admin()));

create policy "active super admins read all opportunities"
  on public.opportunities
  for select
  to authenticated
  using ((select public.is_super_admin()));

create policy "listing attachments active super admins read"
  on public.listing_attachments
  for select
  to authenticated
  using ((select public.is_super_admin()));
