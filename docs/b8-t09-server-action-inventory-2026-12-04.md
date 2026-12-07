# B8-T09 — Server action inventory (04/12/2026)

## Scope and method

A recursive tree review of `lib/**/actions.ts` on `closure/m1-b8` found **27 action modules and 94 exported async server actions**. Each module was read at source level to identify the principal session/role guard, validation pattern and persistence boundary. This is a file-level inventory; it is not yet a complete one-row-per-action-to-RPC map and does not prove effective production RLS/grants.

## Module inventory

| Module | Exported actions | Primary guard / boundary |
|---|---:|---|
| `lib/account/actions.ts` | 3 | Supabase authenticated user; active-profile check for profile/password changes; own-account status RPC |
| `lib/admin/account-management-actions.ts` | 2 | Active Super Admin context; account status/password recovery RPCs |
| `lib/admin/actions.ts` | 1 | Active Super Admin context; listing moderation RPC |
| `lib/admin/advertising-actions.ts` | 8 | Active Super Admin context; advertising, partner campaign and payment RPCs |
| `lib/admin/business-governance-actions.ts` | 4 | Active Super Admin context in shared runner; UUID/state validation and 8–500 character reason; guarded governance RPCs |
| `lib/admin/opportunity-actions.ts` | 1 | Active Super Admin context; opportunity moderation RPC |
| `lib/admin/partner-access-actions.ts` | 1 | Active Super Admin context; reasoned partner-access revocation RPC |
| `lib/admin/partner-billing-actions.ts` | 2 | Active Super Admin context; reasoned partner-business linkage with immutable relationship audit and reasoned catalogue-price RPC with immutable before/after audit |
| `lib/admin/partner-institutional-actions.ts` | 22 | Every export calls shared `adminContext()`, which repeats active Super Admin authorization; Zod/UUID/date/amount validation; guarded RPCs plus RLS-backed writes |
| `lib/admin/platform-staff-actions.ts` | 1 | Active Super Admin context; reasoned platform-staff status RPC |
| `lib/advertising/actions.ts` | 2 | `requireNormalAccount()`; business access check; atomic credit/M-Pesa purchase RPCs |
| `lib/auth/actions.ts` | 3 | Public authentication flows; Zod validation, Supabase Auth, constrained post-login destination and role-aware routing |
| `lib/auth/recovery-actions.ts` | 2 | Public reset request with non-enumerating response; recovered-password update requires a valid Supabase user session |
| `lib/businesses/access-actions.ts` | 2 | `requireNormalAccount()`; business membership/ownership checks; RLS-backed writes and access-audit insert |
| `lib/businesses/actions.ts` | 4 | `requireNormalAccount()`; ownership and RLS-backed business writes |
| `lib/businesses/invitation-actions.ts` | 1 | `requireNormalAccount()`; owner/admin membership check; invitation and access-audit writes |
| `lib/commerce/actions.ts` | 11 | `requireNormalAccount()`; per-business management checks; RLS-backed listing/order writes and state-transition RPCs; attachment validation |
| `lib/credit-purchases/actions.ts` | 1 | `requireNormalAccount()`; business management check; 10 MiB/type/signature validation; owner-folder upload; partial unique index as concurrency guard |
| `lib/credit-purchases/admin-actions.ts` | 2 | Active Super Admin context; guarded purchase-decision and wallet-adjustment RPCs |
| `lib/notifications/actions.ts` | 2 | Authenticated user; own-notification updates under RLS |
| `lib/notifications/admin-actions.ts` | 1 | Active Super Admin context; reasoned failure-acknowledgement RPC |
| `lib/opportunities/actions.ts` | 3 | `requireNormalAccount()`; opportunity/application RPC and RLS-backed writes |
| `lib/opportunities/partner-actions.ts` | 2 | `requirePartnerAccount()`; partner-scoped opportunity/application status RPCs |
| `lib/services/actions.ts` | 4 | Normal-account checks for requester actions; active Super Admin context for admin updates/assignment; guarded RPCs |
| `lib/services/checkout-actions.ts` | 3 | Authenticated user and business-role check; Vault runtime RPC for M-Pesa; admin cancellation has a database-side active Super Admin check |
| `lib/support/actions.ts` | 2 | `requireNormalAccount()`; ticket/message creation RPCs |
| `lib/support/admin-actions.ts` | 4 | Active Super Admin context; assignment/status/reply/priority RPCs |

## Cross-cutting findings

- Privileged action modules consistently use `getSuperAdminContext()` directly or through `adminContext()`; the business-governance helper repeats the Super Admin check before every RPC call.
- Tenant-facing actions generally use `requireNormalAccount()`, `requirePartnerAccount()`, explicit business membership checks, Supabase Auth identity and/or RLS.
- The administrative service-order cancellation action is authenticated at the action layer and relies on the database RPC for role enforcement. The migration source confirms the RPC checks for an active `platform_members` row with role `super_admin`, requires a reason and records the actor and adjustment.
- Business access/invitation mutations are now protected below the action layer by migration `20261207160000_b8_t09_business_access_invariants_and_atomic_audit.sql`: membership identity columns are immutable, ordinary managers cannot promote a member to owner or mutate/delete the owner row, and invitation roles cannot grant ownership. Role changes, revocations and invitation creation are recorded by database triggers in the same transaction; the action layer no longer performs a second, non-atomic audit insert.
- Some normal-account profile/business/listing writes are direct table writes under RLS rather than dedicated audit RPCs. Whether every such write has an appropriate database trigger/audit event must be checked against the complete migration history.
- Server actions do not each have a separate IP rate limiter. Public API handlers have route-level limits; auth throttling is delegated to Supabase Auth; state-changing financial operations rely on guarded RPCs, idempotency keys, unique constraints and transaction locks. Sensitive action-specific abuse controls still need an explicit policy review.
- The M-Pesa Edge Function is separately inventoried in the T09 configuration-security inventory. Its GET status query is Super Admin-only but has no separate per-user query throttle.

## Remaining work to close this inventory

1. Produce the exhaustive one-row-per-export matrix with exact RPC/table targets, validation bounds, role guard, audit event, idempotency and failure semantics.
2. Verify every referenced privileged RPC has a database-side active-role check, safe `search_path`, explicit execute grants and row locking where needed.
3. Reconcile direct table writes with RLS policies and audit triggers, especially profile, business, business-membership, partner-account and partner-document operations.
4. Closed in branch: access-role/invitation mutations are transaction-coupled to audit by the B8-T09 trigger migration. CI covers forbidden owner escalation, membership identity changes, owner deletion, owner invitations, ordinary role change/revocation, invitation audit and the privileged ownership-transfer path.
5. Verify effective grants and RLS in the intended non-production Supabase project. No production query, migration, merge or deployment was performed for this source inventory.


## B8-T09 business access hardening — 07/12/2026

- Live read-only policy review found that the manager UPDATE policy on `business_members` constrained business scope but did not freeze `user_id`/`business_id` or forbid direct promotion to `owner`. The owner-managed ALL policy on `business_invitations` also did not constrain the invited role. The action UI excluded these cases, but direct PostgREST writes could bypass the UI checks.
- The new migration adds a database trigger that protects membership identity, owner membership and role values. Only the existing Super Admin ownership-transfer SECURITY DEFINER function (owned by postgres and requiring an active Super Admin JWT) can replace the owner. Initial self-owner membership creation remains valid when the caller is the recorded business owner.
- A separate invitation trigger restricts invitations to admin/operator/member/viewer; ownership transfer remains a separate Super Admin workflow.
- AFTER triggers write ROLE_CHANGED, ACCESS_REVOKED and INVITE_SENT into access_audit_log in the same transaction as the underlying write. If audit insertion fails, the membership/invitation mutation is rolled back. The server actions have been simplified to rely on this database transaction rather than a follow-up audit request.
- Isolated PostgreSQL CI passed for the new migration and verifies the owner escalation, membership identity mutation, owner deletion, owner invitation, transactional audit events and Super Admin transfer path.
- The migration has not been applied to the connected Supabase project. Its live RLS policies remain unchanged until an approved non-production rollout.


- Direct RLS policy review also identified mutable owner_id fields on businesses and listings. Migration 20261207160000_b8_t09_business_access_invariants_and_atomic_audit.sql now blocks direct business owner changes except through the existing reasoned Super Admin ownership-transfer RPC, and makes listing owner_id immutable after creation. CI verifies both direct-write denials and the privileged transfer path.

## Source-level recheck after least-privilege changes — 07/12/2026

The current branch source was rechecked against the direct table grants removed in the B8-T09 migrations. The review focused on write paths that could otherwise regress when table-level UPDATE/DELETE/TRUNCATE privileges are reduced.

- `lib/account/actions.ts`: profile creation uses explicit `id/full_name` column-level INSERT and `full_name` UPDATE grants; M-Pesa settings use UPSERT. The new database trigger on `user_payment_settings` preserves UPSERT conflict handling while freezing `user_id/created_at` and controlling timestamps.
- `lib/commerce/actions.ts`: `saveBuyerInterest` previously used UPSERT even though the buyer-interest table has no UPDATE RLS policy. It now uses INSERT and treats unique violation 23505 as an already-recorded interest. Migration `20261207290000_b8_t09_buyer_interest_nulls_not_distinct.sql` replaces the old nullable UNIQUE constraint with a NULLS NOT DISTINCT constraint, so partial interests are deduplicated without client UPDATE.
- `lib/commerce/actions.ts`: listing and attachment operations remain direct authenticated writes under their existing owner/business-manager RLS policies; owner identity is additionally protected by the B8 database guards. Buyer-interest deletion remains an owner-scoped DELETE.
- `lib/notifications/actions.ts`: the only direct notification mutation is the own-notification read-state update; the notification content guard permits that field while preventing content/recipient mutation.
- `lib/credit-purchases/actions.ts`: request creation remains authenticated INSERT only; Super Admin decisions and wallet adjustments use SECURITY DEFINER RPCs. Proof upload rollback now has an owner-only orphan DELETE Storage policy.
- `lib/services/actions.ts` and `lib/services/checkout-actions.ts`: request creation is direct INSERT; requester quote acceptance/decline, Super Admin quote/status/assignment, service purchase, payment confirmation and cancellation use guarded RPCs. Direct requester UPDATE on `service_requests` is removed.
- `lib/admin/platform-staff-actions.ts`, `lib/credit-purchases/admin-actions.ts` and `lib/services/checkout-actions.ts`: platform-member activation, credit wallet adjustments and platform-service order/subscription state are RPC-managed. The branch removes direct authenticated DML from `platform_members`, wallet/transaction ledgers, service orders and subscription tables.
- `lib/admin/partner-institutional-actions.ts`: Super Admin context is checked before direct partner-account/contract/engagement/contact/report/entitlement/document writes; financial invoice/payment and lifecycle transitions use reasoned RPCs where available.
- `lib/partner/documents.ts`: document-access audit writes use the server-role client, not an authenticated direct table mutation.
- `lib/publications/attachments.ts`: publication attachment creation remains authenticated INSERT under owner RLS; metadata SELECT is now published-only for public callers, with owner/partner/Super Admin draft access.

This is a targeted source-to-grant compatibility review, not yet the exhaustive one-row-per-export matrix. The remaining work item 1 above stays open until every exported action has an explicit row and every database RPC has its own grant/guard/search-path review.
