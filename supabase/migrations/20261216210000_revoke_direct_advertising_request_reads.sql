-- Advertising requests are managed through privileged server-side workflows.
-- Direct client reads are not needed and must remain unavailable even if an RLS
-- policy is accidentally introduced later.
revoke select on table public.advertising_requests from anon, authenticated;
