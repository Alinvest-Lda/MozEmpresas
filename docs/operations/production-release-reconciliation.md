# Production release reconciliation — 17 December 2026

> **Historical snapshot — superseded for the current B6/B8-T05 release review.** The baseline below records 17 December state and must not be used as the current remote migration head. The 21 December read-only baseline is `20261219100203`; see `docs/migration-effect-reconciliation-2026-12-21.md` and `docs/operations/b6-b8t05-integrated-release-runbook.md`. No migration replay or history repair is authorised by this note.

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

PR #15 remains open at head `8a45b4d836f8f436a9c3392c9f4a2c25ac3e522f`. GitHub reports it mergeable at the Git level but blocked by repository review requirements. The full CI run for this exact head completed successfully with 17/17 checks. No production migration or deployment was performed.

## Policy composition and CI follow-up — 17 December 2026

### Permissive RLS policy review

The live policy catalogue contains 29 advisor findings for multiple permissive policies. A targeted review of the overlapping table/command groups confirms that the warnings are not, by themselves, proof of unrestricted access: PostgreSQL combines applicable permissive policies with OR semantics, so each group must be reviewed as one effective predicate.

The most consequential overlaps found in the remote schema are:

- `businesses`: manager, owner and Super Admin SELECT/UPDATE paths overlap.
- `listings`: the platform-staff SELECT predicate currently also includes published listings, owners and business managers; a separate published-listings policy also exists. This can preserve member visibility through an archived business despite the public policy's archive condition.
- `listing_attachments`: the public-published policy checks publication status but does not yet check whether the linked business is archived.
- `commerce_orders` and `commerce_order_items`: buyer and seller paths are separate and intentionally combine for participants; the seller-side policy does not consistently require an active seller business.
- `financial_documents` and `financial_payments`: business-manager and partner-account visibility are distinct paths; historical financial reads are intentionally retained.
- `opportunities`, `opportunity_applications`, `service_requests` and `support_messages`: separate partner, applicant, requester and staff paths are role- or identity-scoped.

The archive-boundary migrations already present on the integration branch address the confirmed listing/attachment and secondary-resource gaps: T13 narrows the platform-staff listing policy and manager scope; T15 adds the active-business condition to published listing attachments and listing media, and closes archived-business write paths for lead activity, partner relationships, promotion targets and service requests. These protections are validated in isolated PostgreSQL jobs. They are not active in production until the controlled migration release is completed.

The six partner-account SECURITY DEFINER list functions previously singled out were also inspected individually. Each obtains its account boundary through `current_partner_account_id()`, which requires a non-null authenticated user, an active membership, an active/portal-enabled partner account, an active partner profile, and exactly one eligible account. Anonymous EXECUTE is denied for the six functions. No blanket privilege change is warranted from this sample.

### CI failure diagnosis and correction

The CI run for `0ee1c31dc23a923aaacac9e2e1d429cd74df3422` had one infrastructure failure: the local Supabase database could not bind its fixed default port `54322` in the HTTP integration job. All other jobs in that run passed.

The workflow was updated in commit `8f7cd0b07b263019628f6a91cf705fbc064ec892` to use a named isolated CLI stack (`--stack ci`) for start, status and stop. This uses the CLI's isolated local-project port allocation instead of the fixed default local-development ports.

A fresh CI run for commit `a1c417214dca5d8f708b6932f781f8a6193a4183` completed successfully: all 17/17 check-runs passed, including the HTTP Storage integration job. The named isolated CLI stack (`--stack ci`) resolved the fixed-port collision observed in the earlier run.

### Current release gate

- Public schema RLS: 92/92 base tables have RLS enabled.
- SECURITY DEFINER public functions: 131; all have explicit function-level search_path settings.
- Authenticated-executable SECURITY DEFINER functions: 76. Catalogue review shows 70 reference `auth.uid()` and 6 partner-account read functions delegate to `current_partner_account_id()`. The six delegated functions were inspected individually: the helper enforces authenticated identity, active membership, active and portal-enabled partner account, active partner profile, and exactly one eligible account; anonymous EXECUTE is denied. Twelve functions reference administrative helper checks. This is a scoped review result, not a blanket approval of every function; remaining mutation and sensitive-read paths still require individual semantic review.
- Multiple permissive policy findings: 29; reviewed by table/command groups, with known archived-business gaps addressed in branch migrations but not yet deployed.
- Migration history equivalence: unresolved; name-only differences are not pending-migration counts.
- Current branch head: `8a45b4d836f8f436a9c3392c9f4a2c25ac3e522f`.
- PR #15 remains open and blocked pending required review; no branch-protection bypass or merge was performed.
- CI for the current branch head: 17/17 checks successful, including the named-stack Storage integration job. Run: `50175129984`.
- Production migration and deployment: not performed.


### Remote schema comparison for release migrations — 18 December 2026

A read-only catalogue comparison against the current remote database confirms that the effects of the six 17 December branch migrations are not yet fully present remotely. The following release-critical objects are still absent:

- `public.advertising_admin_events` does not exist.
- `public.advertising_requests` is missing five expected settlement/audit columns: `payment_method`, `payment_reference`, `paid_amount_mzn`, `paid_at`, and `verified_by`.
- `public.business_promotions` is missing `payment_reference` and `paid_at`.
- The atomic business RPCs `public.create_business_with_owner(...)` and `public.update_business_with_portfolio(...)` do not exist remotely.
- `private.user_managed_business_ids()` and `private.user_administered_business_ids()` do not yet filter archived businesses.

These are direct object-presence checks, not inferences from migration names. They confirm that T13/T14 and the advertising reconciliation changes must remain in the controlled release set. T12/T15/T16 must also be reconciled against their exact policy and privilege effects before application. The presence of some related objects does not prove the full migration effect.

The current local/remote history comparison remains 307 local SQL migration files versus 270 remote history records. The 82 local-only and 43 remote-only name-normalised differences remain classification work, not a pending-migration count. No history rows were inserted or altered, no migration was applied, and no production data was changed.

### CI confirmation — 18 December 2026

The full workflow for branch head `8a45b4d836f8f436a9c3392c9f4a2c25ac3e522f` completed successfully. All 17/17 checks passed, including validation, migration hardening, archived-business boundary suites, and private-media HTTP integration. This is CI evidence for the branch commit only; it does not establish production schema equivalence or authorise a production release.
