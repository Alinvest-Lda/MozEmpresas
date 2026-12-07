-- Audit ledgers are append-only from the application perspective. The
-- partner relationship ledger is trigger-written and immutable; authenticated
-- users only need the existing RLS-filtered read surface.
revoke update, delete, truncate, trigger, references
  on table public.access_audit_log
  from public, anon, authenticated;

revoke insert, update, delete, truncate, trigger, references
  on table public.audit_logs
  from public, anon, authenticated;

revoke insert, update, delete, truncate, trigger, references
  on table public.partner_relationship_audit
  from public, anon, authenticated;

grant select on table public.access_audit_log to authenticated;
grant select on table public.audit_logs to authenticated;
grant select on table public.partner_relationship_audit to authenticated;
