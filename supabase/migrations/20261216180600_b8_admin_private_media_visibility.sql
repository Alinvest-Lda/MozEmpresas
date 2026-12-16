-- B8: active Super Admins need read access to listing attachment metadata.
-- Parent listing and opportunity records already have platform-staff/admin read
-- policies; this closes the remaining listing_attachments RLS gap.
create policy "listing attachments active super admins read"
  on public.listing_attachments
  for select
  to authenticated
  using ((select public.is_super_admin()));
