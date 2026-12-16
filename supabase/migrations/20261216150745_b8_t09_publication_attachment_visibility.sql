-- Publication attachment metadata must inherit the visibility of the
-- opportunity it belongs to. The publication-media bucket remains public for
-- published opportunities; unpublished attachment paths are not discoverable
-- through the metadata table.
revoke all privileges on table public.publication_attachments
  from public, anon, authenticated;
grant select on table public.publication_attachments to anon;
grant select, insert, delete on table public.publication_attachments to authenticated;

drop policy if exists "publication attachments are publicly readable" on public.publication_attachments;
drop policy if exists "publication attachments published public read" on public.publication_attachments;
create policy "publication attachments published public read"
  on public.publication_attachments
  for select
  to anon, authenticated
  using (
    resource_type = 'OPPORTUNITY'
    and exists (
      select 1
      from public.opportunities o
      where o.id = publication_attachments.resource_id
        and o.status::text = 'PUBLISHED'
    )
  );

drop policy if exists "publication attachments owner partner admin read" on public.publication_attachments;
create policy "publication attachments owner partner admin read"
  on public.publication_attachments
  for select
  to authenticated
  using (
    resource_type = 'OPPORTUNITY'
    and exists (
      select 1
      from public.opportunities o
      where o.id = publication_attachments.resource_id
        and (
          o.owner_id = (select auth.uid())
          or (
            o.partner_account_id = (select public.current_partner_account_id())
            and public.current_partner_opportunity_role() is not null
          )
          or (select public.is_super_admin())
        )
    )
  );
