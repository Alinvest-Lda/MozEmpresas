# B8 — Production release runbook

> **Historical baseline — do not execute this runbook as a current release sequence.** Its 17–19 December release list predates the verified production head `20261219100203` and does not include B8-T05 or B6. Use `docs/operations/b6-b8t05-integrated-release-runbook.md` and `docs/migration-effect-reconciliation-2026-12-21.md` for the current B6/B8-T05 package. The remaining older B8 migrations still require effect-based reconciliation; this notice does not authorise replay or migration repair.

**Target:** MozEmpresas Supabase production  
**Current gate:** BLOCKED — migration-history drift and schema differences require controlled reconciliation.  
**This document is operational guidance only. No production changes have been made.**

## Release set

After history reconciliation, the intended forward-only release set is:

1. `20261216181500_b8_owner_scoped_private_media_cleanup.sql` — corrects the verified Storage policy gap despite a same-name remote history row under a different version.
2. `20261217100000_b8_transversal_advertising_reconciliation.sql` — advertising audit, settlement evidence, reasoned transitions and metrics.
3. `20261217153000_b8_t12_block_archived_business_service_purchases.sql` — blocks service purchases by members of archived businesses.
4. `20261217160000_b8_t13_exclude_archived_businesses_from_team_admin_scope.sql` — excludes archived businesses from team, listing, subscription and portfolio access; revokes direct promotion DML.
5. `20261217170000_b8_t14_atomic_business_and_portfolio_mutations.sql` — atomic company creation/owner association and company/portfolio replacement.
6. `20261217180000_b8_t15_archived_business_secondary_resource_boundaries.sql` — blocks archived-business listing assets, new leads, new partner links, promotion-target changes and service-request creation while retaining historical reads.

Other historical local versions whose effects are already present should be reconciled in the migration ledger only after the equivalence review documented in `B8-MIGRATION-HISTORY-RECONCILIATION.md`.

## Gate A — Before any production mutation

- Confirm the target Supabase project is `zikjvjzbbfzrelbkaaci`.
- Run `supabase migration list --linked` and preserve the output.
- Run `psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f scripts/release/b8-production-preflight.sql`.
- Confirm the preflight passes against the audited baseline. If the latest migration is no longer `20261216204404`, stop and repeat the schema/history audit.
- Review the migration-history reconciliation matrix and resolve every local/remote mismatch.
- Verify a recoverable backup/PITR point and identify the responsible operator.
- Review the exact SQL diff and confirm that no older F3.73 migration is included.
- Require explicit release approval.

## Gate B — Migration history

Use Supabase CLI linked to the correct project. Do not manually edit `supabase_migrations.schema_migrations`.

For each historical local migration that has already been proven equivalent in production, the controlled history-repair operation is:

```bash
supabase migration repair --status applied <verified-local-version>
```

Do not include `20261216181500` in that repair list; its Storage policy effect is missing.

After the repairs, run:

```bash
supabase migration list --linked
supabase db push --dry-run
```

Stop if the dry run proposes unrelated historical changes, a migration whose equivalent state is uncertain, or anything beyond the approved release set. Do not use `--include-all` to force through unresolved history drift.

## Gate C — Apply and verify

Only after approval and a clean dry run:

1. Apply the reviewed pending migrations through the linked Supabase migration workflow.
2. Run `scripts/release/b8-production-postflight.sql` with `ON_ERROR_STOP`.
3. Confirm the migration ledger contains all five 17-Dec B8 versions and the Storage correction version.
4. Run targeted smoke tests for:
   - archived owner/member purchase denial through M-Pesa and credits;
   - archived business listing, attachment, media and subscription read isolation;
   - Super Admin read/review paths;
   - direct promotion DML denial;
   - audited advertising status changes and settlement evidence;
   - atomic business creation and owner membership;
   - atomic business and portfolio update rollback;
   - denial of new lead, partner relationship, promotion-target and service-request operations for archived businesses.
5. Confirm no existing businesses were orphaned and no portfolio rows were lost.
6. Preserve all SQL output and the before/after migration ledger.

## Gate D — Application deployment

- Deploy only the application commit whose RPC signatures match the applied database schema.
- Confirm Vercel production deployment is READY and references the approved commit.
- Smoke-test public directory, owner dashboard, business creation/editing, archived business behavior, advertising administration and partner portal.
- If any gate fails, stop promotion and use the approved recovery plan; do not make ad-hoc production edits.

## Current read-only production baseline

At the time of audit:

- Latest migration row: `20261216204404 restrict_business_member_management_to_admins`.
- 1 business row; 0 archived businesses; 0 missing owner-membership rows.
- The two atomic B8-T14 RPCs are absent.
- The B8 advertising admin event table is absent.
- Direct authenticated DML on `business_promotions` is still granted.
- Direct SELECT on `advertising_requests` is already revoked.
- M-Pesa defaults are shortcode `902809` and sandbox test amount `500`; this does not mean credentials or production payments are configured.

## Approval boundary

This runbook does not authorise production changes. Migration-history repair, schema migration, application merge and deployment each require explicit release approval.


## Release-set extension — code baseline 19 December 2026

The release set above is the 17-Dec baseline and is no longer a complete inventory of the current application/database code. Do not use its six-item list as the final release manifest. The following migrations were subsequently integrated into `main` and must be included in the same compatibility review before any production release:

7. `20261218010000_b8_t16_commerce_order_active_business_guard.sql` — enforces active listing/business availability inside the privileged commerce-order creation path and serializes the check against archival.
8. `20261218020000_b8_t17_atomic_business_archival.sql` — centralises owner-authorised, idempotent self-service business archival.
9. `20261218030000_b8_t18_collision_safe_business_creation.sql` — resolves concurrent business slug collisions inside the atomic business/owner creation operation.
10. `20261218040000_f373_atomic_owner_opportunity_lifecycle.sql` — enforces personal opportunity status transitions atomically at the database boundary.
11. `20261218050000_f375_atomic_listing_lifecycle.sql` — enforces owner/business scope and listing lifecycle transitions atomically.
12. `20261219060000_b8_partner_opportunity_owner_only_authorization.sql` — restricts partner opportunity lifecycle operations to the active account owner and removes direct table-write paths that bypass the transition RPCs.

The 19-Dec migration also requires the dedicated CI fixtures and verification scripts committed with it. The current code baseline has passed the full CI workflow on `e83e0ddad6e04913ca8099161c6574e1c49a1320` (18/18 jobs). This is isolated CI evidence only; it does not establish that any of these migrations are present in production.

Before release, update the migration-history mapping, production-shaped rehearsal, preflight and postflight assertions to cover this extended set and its dependencies. Re-run the read-only production schema/history audit against the current live database; the 17-Dec baseline in this runbook must not be treated as current. Do not apply, repair, or deploy any item without explicit release approval.
