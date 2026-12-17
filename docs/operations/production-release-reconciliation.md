# Production release reconciliation — 17 December 2026

## Purpose

This note records the verified difference between the current remote database and the release branch. It is a deployment gate, not an instruction to apply migrations automatically.

## Remote state observed

Project: `zikjvjzbbfzrelbkaaci`

- Latest migration-history version observed: `20261216204404`.
- The release branch contains six subsequent migrations dated 17 December 2026.
- The current remote schema does not yet contain all of their effects.
- No production migration was applied during this inspection.

## Confirmed schema gaps

The following were queried directly from the remote PostgreSQL catalog:

1. Advertising reconciliation:
   - `public.advertising_admin_events` does not exist.
   - `public.advertising_requests` is missing `payment_method`, `payment_reference`, `paid_amount_mzn`, `paid_at`, and `verified_by`.
   - `public.business_promotions` is missing `payment_reference` and `paid_at`.
2. Archived-business boundaries:
   - `private.user_managed_business_ids()` and `private.user_administered_business_ids()` do not yet exclude archived businesses.
   - Existing policies for listing attachments, listing media, buyer interests, partner relationships, promotion targets, and service requests do not consistently enforce the active-business boundary.
   - The two atomic business/portfolio RPCs introduced by the release branch are not yet present in the remote schema.
3. Private invitation grants:
   - `private.partner_access_grants` currently has RLS disabled.
   - Direct SELECT is not granted to `anon` or `authenticated`, and `anon` has no USAGE on the `private` schema. The release migration adds defence in depth by enabling RLS without client-facing policies.

## Release migration sequence

Apply only after the historical migration equivalence review and a production backup. Preserve this order:

1. `20261217100000_b8_transversal_advertising_reconciliation.sql`
2. `20261217153000_b8_t12_block_archived_business_service_purchases.sql`
3. `20261217160000_b8_t13_exclude_archived_businesses_from_team_admin_scope.sql`
4. `20261217170000_b8_t14_atomic_business_and_portfolio_mutations.sql`
5. `20261217180000_b8_t15_archived_business_secondary_resource_boundaries.sql`
6. `20261217190000_b8_private_partner_access_grants_rls.sql`

The team-scope migration precedes the secondary-resource migration because the latter reuses the private active-business scope helpers.

## Automated evidence

The release branch's CI run for commit `b5ba511d1b19b05c90a63caf04ce681f0d27ff02` completed all 17 check runs successfully. This includes isolated PostgreSQL coverage for advertising reconciliation, archived-business purchase restrictions, team scope, atomic business/portfolio mutations, secondary-resource boundaries, and private invitation-grant RLS.

These checks validate the branch migrations against isolated fixtures. They do not mean that the remote production schema has already been changed.

## Mandatory release gate

Before production application:

- Complete the content/effect mapping for historical local-only and remote-only migration names; do not infer pending status from filename differences.
- Confirm the remote schema still matches the recorded pre-release state, or refresh this note if it has changed.
- Take and verify a recoverable database backup.
- Apply the six migrations in the sequence above through the controlled release process.
- Re-query the expected tables, columns, functions, RLS flags, grants, and policy definitions.
- Record the applied migration versions and retain the CI run and post-application evidence.

Do not use a blanket schema push or manually mark migrations as applied to bypass this gate.
