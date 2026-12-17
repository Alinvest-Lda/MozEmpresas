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

## Updated reconciliation snapshot — 17 December 2026, 21:56 CAT

### Migration history identity check

A fresh read returned 270 remote migration-history records (latest version remains `20261216204404`) and 307 local migration files on `integration/transversal-e2e-closure`.

After removing timestamp prefixes and normalising punctuation/case, 225 local filenames match a remote migration name. There are 82 local names without an exact normalised-name match and 43 remote names without an exact normalised-name match.

These are identity differences only. They include legacy naming, renamed or consolidated migrations, and possible historical entries; they must not be treated as 82 pending migrations or 43 missing source files. The semantic/effect mapping is still open. No attempt was made to mark migration history records manually or to apply unmatched files.

### Fresh remote catalog security snapshot

Direct PostgreSQL catalog queries returned:

- 92 public base tables.
- 0 public base tables with RLS disabled.
- 131 public SECURITY DEFINER functions.
- 0 public SECURITY DEFINER functions without an explicit function-level `search_path` setting.

The Supabase security issue report still flags 76 authenticated-executable SECURITY DEFINER functions for individual review, alongside 29 multiple-permissive-policy findings and a warning that compromised-password protection is disabled. These findings require function-by-function authorisation review; they do not justify blanket revocation. The available checks did not provide a way to enable the compromised-password setting from this workflow.

This snapshot does not replace the object-level checks above and does not imply that every policy or function is correct. It narrows the current database hardening work to policy composition, function authorisation semantics, and the known release-schema gaps.

### Pull request state

PR #15 remains open and is mergeable at head `a07dc26057ab334306ef738ca3ed94b3cec12a37`. The repository's required review gate remains in force. The most recent successful full CI evidence is still the 17/17 run for `b5ba511d1b19b05c90a63caf04ce681f0d27ff02`; the later documentation-only commit did not produce a new CI run. No production migration or deployment was performed in this update.
