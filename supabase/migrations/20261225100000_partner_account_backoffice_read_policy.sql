-- Allow internal staff with explicit Partner read permission to inspect
-- institutional account records without granting relationship mutations.
drop policy if exists partner_accounts_backoffice_read on public.partner_accounts;
create policy partner_accounts_backoffice_read
  on public.partner_accounts
  for select
  to authenticated
  using (public.has_platform_permission('partners.view'));
