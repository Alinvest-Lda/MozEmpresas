# Rollback — B8-T10 listing status RPC boundary

**Forward migration:** `supabase/migrations/20261221240000_b8_t10_listing_status_rpc_boundary.sql`

**Rollback script:** `scripts/rollback/20261221240000_b8_t10_listing_status_rpc_boundary.sql`

## Scope and impact

The forward migration is DDL-only. It does not alter or delete listing records. It:

- Creates `owner_change_listing_status_f375` as a SECURITY DEFINER RPC with explicit owner/active-business-manager checks.
- Restricts direct authenticated UPDATE to listing content columns.
- Removes the creator-only update path for listings attached to a business; only an active business owner/manager or platform staff can edit those listings.
- Routes status changes through the lifecycle RPC.

Preflight against production confirmed that `public.listing_status` exists, the target RPC did not exist, authenticated had table-wide UPDATE, and the existing policy matched the rollback definition below.

## Rollback sequence

1. Stop further application deployments and revert Vercel to the previous READY production deployment:
   - Deployment: `dpl_34GBy1LFbyBNWhR3Y5yNXhj8Q26j`
   - URL: `https://moz-empresas.vercel.app`
2. Execute `scripts/rollback/20261221240000_b8_t10_listing_status_rpc_boundary.sql` against the same Supabase project, only after confirming the forward migration is present.
3. Verify:
   - `has_table_privilege('authenticated','public.listings','UPDATE') = true`
   - `has_column_privilege('authenticated','public.listings','status','UPDATE') = true`
   - `owner_change_listing_status_f375` no longer exists (it was absent before this release).
   - The original `business managers update listings` policy is restored.
4. Run the existing listing lifecycle and listing update smoke checks against the rolled-back application.

The rollback intentionally restores the prior permission model and therefore reopens the listing status/creator authorization weakness. It is a release-recovery procedure, not a desired steady state. Reapply the forward migration after correcting any release defect.

No PITR or data restore is required for this migration because it changes privileges, a policy and a function only; no business data is transformed.
