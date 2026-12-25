-- Super Admin already inherits the equivalent Partner backoffice permissions.
-- Remove redundant permissive policies without changing effective visibility.
drop policy if exists partner_documents_super_admin_read on public.partner_documents;
drop policy if exists partner_documents_super_admin_insert on public.partner_documents;
drop policy if exists partner_operational_audit_admin_read on public.partner_operational_audit;
drop policy if exists partner_relationship_audit_admin_read on public.partner_relationship_audit;
