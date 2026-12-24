-- Delegate institutional partner backoffice table access to explicit platform permissions.
-- Approval and financial settlement permissions remain separate from relationship management.

drop policy if exists partner_accounts_admin_manage_f326 on public.partner_accounts;
create policy partner_accounts_admin_manage_f326
  on public.partner_accounts for all to authenticated
  using (public.has_platform_permission('partners.manage'))
  with check (public.has_platform_permission('partners.manage'));

drop policy if exists partner_contacts_admin_all on public.partner_contacts;
create policy partner_contacts_admin_all
  on public.partner_contacts for all to authenticated
  using (public.has_platform_permission('partners.manage'))
  with check (public.has_platform_permission('partners.manage'));

drop policy if exists partner_contracts_admin_all on public.partner_contracts;
create policy partner_contracts_admin_all
  on public.partner_contracts for all to authenticated
  using (public.has_platform_permission('partners.contracts.manage'))
  with check (public.has_platform_permission('partners.contracts.manage'));

drop policy if exists partner_engagements_admin_all on public.partner_service_engagements;
create policy partner_engagements_admin_all
  on public.partner_service_engagements for all to authenticated
  using (public.has_platform_permission('partners.manage'))
  with check (public.has_platform_permission('partners.manage'));

drop policy if exists partner_reports_admin_all on public.partner_report_deliveries;
create policy partner_reports_admin_all
  on public.partner_report_deliveries for all to authenticated
  using (public.has_platform_permission('partners.reports.manage'))
  with check (public.has_platform_permission('partners.reports.manage'));

drop policy if exists partner_admin_manage_financial_documents_f326 on public.financial_documents;
create policy partner_admin_manage_financial_documents_f326
  on public.financial_documents for all to authenticated
  using (public.has_platform_permission('commercial.manage'))
  with check (public.has_platform_permission('commercial.manage'));

drop policy if exists partner_admin_manage_financial_payments_f326 on public.financial_payments;
create policy partner_admin_manage_financial_payments_f326
  on public.financial_payments for all to authenticated
  using (public.has_platform_permission('commercial.manage'))
  with check (public.has_platform_permission('commercial.manage'));
