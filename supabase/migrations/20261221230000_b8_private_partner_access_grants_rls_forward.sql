-- Forward-only reconciliation of the historical private partner grants RLS effect.
-- The original migration predates the current remote head and must not be replayed.
-- Keep this table inaccessible to direct client roles; trusted SECURITY DEFINER
-- routines owned by postgres remain the intended access path.
alter table private.partner_access_grants enable row level security;

comment on table private.partner_access_grants is
  'Private partner invitation grants. RLS is enabled with no client policies; access is limited to trusted server/database routines.';
