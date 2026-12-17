# B8 — Production schema drift and reconciliation gate

**Audit date:** 17 December 2026  
**Supabase project:** `zikjvjzbbfzrelbkaaci`  
**Scope:** read-only comparison of production migration history and selected live definitions against the integration work.  
**Important:** this document records observations only. No production migration, data mutation, deployment, or merge was performed.

## Executive finding

Production is behind the integration branch for the B8 business-governance and advertising-reconciliation work. The production migration history query returned no entries at or after `20261217000000`, and the latest recorded migration was `20261216204404 restrict_business_member_management_to_admins`.

The live database also confirms that several integration safeguards are not yet present in production. This is a release-blocking drift, not a reason to apply migrations blindly.

## Verified production observations

| Area | Production observation | Expected integration state |
|---|---|---|
| Archived business access scope | `private.user_managed_business_ids()` and `private.user_administered_business_ids()` do not filter `businesses.archived_at` | B8-T13 excludes archived businesses from both scopes |
| M-Pesa service purchase | `create_mpesa_platform_service_order` checks `archived_at IS NULL` for the owner path, but its `business_members` path has no active-business join | B8-T12 checks active business status for both owner and member paths |
| Credit service purchase | `purchase_platform_service_with_credits` has the same owner/member asymmetry | B8-T12 checks active business status for both owner and member paths |
| Atomic business creation | `public.create_business_with_owner(...)` is absent | B8-T14 creates the business and owner membership in one transaction |
| Atomic business/portfolio update | `public.update_business_with_portfolio(...)` is absent | B8-T14 updates business details and replaces portfolio media in one transaction |
| Advertising reconciliation | `public.advertising_admin_events` is absent | B8 reconciliation migration creates the administrative audit event table and associated controls |
| Listing attachments and media | Existing insert/delete/read policies do not test `businesses.archived_at`; published attachment/media policies still expose records for archived businesses | B8-T15 restricts manager writes/private reads and public reads to active businesses |
| Buyer interests and leads | Insert/delete policies do not test archived business state | B8-T15 blocks new lead activity and deletion for archived businesses while retaining historical reads |
| Partner relationships | Write policy does not validate that both businesses are active | B8-T15 requires both sides of a relationship to be active for mutations |
| Promotion targets | Create/read policies do not validate active business status | B8-T15 blocks new targets for archived businesses |
| Service requests | Requester-create policy permits an archived business | B8-T15 blocks new requests from archived businesses while retaining historical access |
| Listing-media Storage | Published listing attachment Storage policy permits owner-prefix and archived-business paths without checking active status | B8-T15 narrows public reads to published listings of active businesses and preserves explicit uploader/admin access paths |

## Migration-history observation

The latest recorded production migration returned by the read-only query was:

- `20261216204404 restrict_business_member_management_to_admins`

No production history rows were returned for the integration migrations introduced on 17 December, including:

- `20261217100000_b8_transversal_advertising_reconciliation.sql`
- `20261217153000_b8_t12_block_archived_business_service_purchases.sql`
- `20261217160000_b8_t13_exclude_archived_businesses_from_team_admin_scope.sql`
- `20261217170000_b8_t14_atomic_business_and_portfolio_mutations.sql`\n- `20261217180000_b8_t15_archived_business_secondary_resource_boundaries.sql`

The migration history is not a substitute for schema inspection; both were checked for the specific objects and functions listed above.

## Required reconciliation sequence

1. Freeze production schema changes until the release set is reviewed as a whole.
2. Reconcile the migration chain and duplicate historical entries before applying anything. Do not replay older migrations blindly.
3. Validate the complete forward-only B8 reconciliation set against a production-shaped isolated database.
4. Confirm the exact production definitions, grants, RLS policies, triggers, Storage policies, and dependent RPC signatures that each migration will replace.
5. Obtain explicit release approval.
6. Apply the approved migrations in a controlled order, then run post-migration SQL assertions for archived-business scope, service-purchase guards, atomic business RPCs, advertising audit events, and grants.
7. Deploy the matching application commit only after the database gate passes.
8. Verify production behaviour and deployment commit alignment; retain rollback/forward-fix evidence.

## Release constraints

- Do not use direct table writes to restore archived businesses.
- Do not reapply the historical advertising migration F3.73 without reconciling the F4.05 transfer-expiry behaviour.
- Do not weaken RLS or grant direct client DML to restricted advertising/payment tables.
- Do not treat a successful isolated CI fixture as proof that production has been migrated.
- Do not deploy or apply migrations without explicit release authorization.
