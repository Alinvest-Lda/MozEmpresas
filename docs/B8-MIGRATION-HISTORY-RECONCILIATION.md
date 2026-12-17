# B8 — Production migration-history reconciliation

**Audit date:** 17 December 2026  
**Project:** `zikjvjzbbfzrelbkaaci`  
**Purpose:** reconcile the local migration ledger with verified production state before a controlled release.  
**Execution status:** read-only audit only. No migration-history repair or production DDL has been performed.

## Verified production migration head

The latest row in `supabase_migrations.schema_migrations` is:

- `20261216204404 restrict_business_member_management_to_admins`

The production history includes multiple rows with the same migration name but different versions. This indicates historical timestamp/name drift. It does not, by itself, prove that every current local migration body was applied identically.

## Local/remote version mapping

| Local migration version | Local migration | Production history evidence | Live-state evidence | Release treatment |
|---|---|---|---|---|
| `20261216170000` | B8-T10 subscription read scope | Same name under `20261216162922` and `20261216192454` | Policy exists with owner/member/Super Admin scope | Verify and repair local version as applied; T13 now adds archived-business filtering |
| `20261216171500` | B8-T11 initial service-request history | Same name under `20261216163132` and `20261216192547` | Trigger and function exist; INSERT records initial event and status changes retain non-blocking notification-failure handling | Verify and repair local version as applied |
| `20261216180000` | M-Pesa configuration defaults | Same name under `20261216160727` and `20261216192603` | Defaults are shortcode `902809` and sandbox test amount `500` | Verify and repair local version as applied |
| `20261216180500` | M-Pesa shortcode/Vault rotation fix | Same name under `20261216161110` and `20261216192623` | Internal save RPC uses `mozempresas_mpesa_public_key`; Super Admin read RPC exists with expected metadata-only response | Verify full function definitions, then repair local version as applied |
| `20261216180600` | Super Admin private-media visibility | Same name under `20261216192636` | Listing-attachment Super Admin SELECT policy exists | Verify policy expression, then repair local version as applied |
| `20261216181500` | Owner-scoped private-media cleanup | Same name under `20261216192650` | Current Storage read policies do **not** include the uploader's own UUID-prefix access clause present in the local migration | Do not mark applied; execute this forward-only policy migration after review |
| `20261216200551` | Restrict business-member administration to admins | Same name under `20261216204404` | Administration helper and update/delete policies exist with owner/admin scope | Verify exact function and policy definitions, then repair local version as applied |
| `20261216210000` | Revoke direct advertising-request reads | No exact local version in remote history | Direct SELECT is already unavailable to both anon and authenticated | Verify grants, then repair local version as applied |
| `20261217100000` | Advertising reconciliation | Not present | `advertising_admin_events` absent; reconciliation controls absent | Apply as part of B8 release |
| `20261217153000` | B8-T12 archived-business purchase guards | Not present | M-Pesa and credit RPC member paths lack active-business guard | Apply as part of B8 release |
| `20261217160000` | B8-T13 archived-business access boundaries | Not present | Manager scopes and related read/write policies still permit archived-business access in several paths | Apply updated migration as part of B8 release |
| `20261217170000` | B8-T14 atomic business and portfolio mutations | Not present | Both atomic RPCs are absent | Apply as part of B8 release |
| `20261217180000` | B8-T15 secondary-resource boundaries | Not present | Archived listing attachments/media, buyer-interest writes, partner links, promotion targets and service-request creation still have direct policy paths | Apply as part of B8 release |

## Additional verified drift

1. `storage.objects` policies named `published listing attachments storage read` and `published opportunity attachments storage read` exist, but their current definitions do not include the local migration's uploader UUID-prefix clause. The matching local migration must not be treated as applied based only on the historical name.
2. Authenticated currently has direct INSERT, UPDATE and DELETE privileges on `public.business_promotions`. B8-T13 revokes those privileges and retains the intended read path.
3. The current subscription-read policy and listing-read policies query owners/members directly. They can continue exposing records for archived businesses even after helper scopes are narrowed. The updated B8-T13 now closes those permissive read-policy paths while retaining Super Admin review.
4. Direct SELECT on `public.advertising_requests` is already unavailable to anon and authenticated, despite the local `20261216210000` version being absent from history.
5. A read-only data check found 1 business, 0 archived businesses and 0 businesses missing an owner membership at audit time. This is a point-in-time observation, not a guarantee against later changes.

6. Listing attachment and listing-media RLS policies allowed owners/members to read or mutate media for archived listings, and public media policies checked publication status without consistently checking the linked business state.
7. New business operations were also still possible through direct policies for buyer-interest creation/deletion, partner-relationship writes, promotion-target insertion and service-request creation when the related business was archived.
8. B8-T15 now separates operational writes from historical reads: archived businesses retain historical buyer-interest, partner-relationship, promotion-target and service-request visibility for authorised participants, while new activity is blocked. Listing attachments/media are hidden from ordinary owners/members and the public when the linked business is archived; Super Admin review and uploader-owned pending-upload cleanup remain available.

## Safe migration-history procedure

Do not delete or rewrite existing remote history rows. Do not run a blanket `supabase db push` while the version mismatch remains unresolved.

1. Run `supabase migration list --linked` and preserve the full output.
2. Compare every local pending version against the mapping above and the current live object definitions.
3. For local versions whose effects are verified as already present, use `supabase migration repair --status applied <version>` only after a reviewer confirms the equivalence. Candidate versions are listed in the table; do not include `20261216181500`.
4. Keep `20261216181500` pending because its live Storage policy effect is incomplete.
5. Review the output of `supabase db push --dry-run`. It must show only the intended forward-only work, including the missing Storage policy correction and the four 17-Dec B8 migrations. If it proposes unrelated historical migrations, stop and reconcile further.
6. Take/verify a recoverable production backup and obtain explicit release approval before applying anything.
7. Apply the approved migration set, then run `scripts/release/b8-production-postflight.sql`.
8. Preserve the migration-list output, preflight/postflight results, CI run, deployment commit and production verification evidence.

## Non-negotiable constraints

- Do not use `migration repair` as a substitute for checking live definitions.
- Do not mark `20261216181500` applied until the uploader-prefix policy is present and verified.
- Do not replay the older advertising migration F3.73; it can replace F4.05's 24-hour bank-transfer expiry semantics.
- Do not manually insert/delete migration-history rows.
- Do not grant direct client DML on advertising or payment tables.
- Do not apply migrations, repair history, merge the PR or deploy without explicit approval.
