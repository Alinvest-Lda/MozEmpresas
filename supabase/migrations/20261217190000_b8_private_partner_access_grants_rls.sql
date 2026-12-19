-- Keep invitation grants inaccessible through direct PostgREST table access.
-- The table is intentionally private and has no client-facing policies.
-- Trusted SECURITY DEFINER routines remain the only database access path;
-- their own authorization checks and EXECUTE grants remain authoritative.
alter table private.partner_access_grants enable row level security;

comment on table private.partner_access_grants is
  'Private partner invitation grants. RLS is enabled with no client policies; access is limited to trusted server/database routines.';
