# B8-T09 — Configuration/security control inventory

Updated 26/11/2026. No secrets or actual environment values are copied here.

| Surface | Source of truth | Current control | Open implementation/validation note |
|---|---|---|---|
| Authentication/RBAC | Supabase auth + profiles/memberships; server helpers | server-side role checks, RPC guards, fail-closed admin routes | finish route/action matrix and validate RLS/grants |
| M-Pesa sandbox | environment-backed client config | sandbox gating, required service-provider code; no ambiguous retries; settlement reconciliation | confirm env inventory with deployment owner; do not reveal values |
| Resend reports | RESEND_API_KEY, RESEND_FROM_EMAIL | send disabled without configured key/sender; send marked only on provider ID | delivery-failure/retry audit |
| Partner access | private partner grant table + claim RPC | hashed tokens, identity binding, active account and single active membership guards | review private-schema grants defensively |
| Rate limit | lib/security/rate-limit.ts | trusted proxy IP resolution; fail closed if unavailable; financial audit and M-Pesa configuration endpoints have separate read/write limits | inventory all remaining routes/actions and limits |
| Uploads | private partner-documents and opportunity attachment storage | size/type checks, private/signed access, versioning for partner docs | durable cleanup/recovery queue; review all storage policies |
| Admin security headers | next.config.ts | HSTS, nosniff, frame denial, referrer and permissions policy, opener isolation | CSP withheld until third-party/script inventory complete |
| Feature/catalog | database active flags and catalogue rows | active catalogue checks at request boundaries | ensure settings mutation is reasoned/audited where privileged |
| Runtime errors | route/page query error states | critical admin surfaces increasingly distinguish errors from empty states | complete route-by-route audit; no telemetry vendor assumed |
| Secrets | deployment environment + Supabase Vault for M-Pesa API credentials | server-only use; no rendering of values; M-Pesa config GET returns presence flags only | no read-only access to Vercel secret values; document variable names only |

## Removal/unsafe controls
- No speculative migration ledger cleanup.
- Compatibility redirect is retained.
- Historical multi-manager records remain data only; no active UI path.
- No unverified webhook route or production payment mode is reintroduced.
- RLS must not be enabled or changed without explicit policy design and permission inventory.


## Update — 04/12/2026: M-Pesa administration API hardening

`app/api/admin/integrations/mpesa/route.ts` now applies independent rate limits after the Super Admin gate: 60 configuration reads per 60 seconds and 20 writes per 60 seconds. The write endpoint rejects a declared or actual JSON body larger than 16 KiB before calling the configuration RPC. The rate limiter uses only the configured trusted reverse-proxy address and fails closed with 503 when the trusted address or rate-limit backend is unavailable; excess requests return 429. The endpoint does not log or return credential values. Commit: `3c35555d886ca4423517438014493ece5837cde0`.

This closes the rate-limit and bounded-write elements for this specific M-Pesa configuration route only. It does not close the full T09 inventory: remaining API routes/actions, Storage policies, environment/config audit and system error reporting still require review. No tests, SQL execution, deployment or production configuration change was performed in this tranche.


## Reconciliation — 04/12/2026 (administrative control surfaces)

Source review on `closure/m1-b8` confirms the following implemented controls in the reviewed surfaces:

- `app/dashboard/admin/layout.tsx` applies the shared `requireSuperAdmin` server gate to the Super Admin route tree; `getSuperAdminContext` independently verifies the authenticated user and an active `platform_members` row with role `super_admin`. The notification-failure page also performs its own authorization check, and its acknowledgement server action repeats the check before calling the Super Admin-only RPC.
- The M-Pesa configuration route gates both methods before processing input, applies separate read/write limits, bounds the actual request body as well as the declared content length, validates the JSON shape, returns generic error codes, and marks successful responses `no-store`. It does not return credential values.
- The publication orphan scan/cleanup endpoints use Super Admin authorization, database-backed rate limits, bounded scan/delete counts, strict bucket/path validation, a second eligibility check before deletion, and audit RPCs. Storage RLS is intended to repeat age/no-reference eligibility checks; this remains subject to policy-level review and non-production execution.
- Reviewed service quote/assignment and support administration actions repeat server-side Super Admin or authenticated-account checks and delegate privileged state transitions to guarded RPCs. This is evidence for those named actions only, not a complete application-wide route/action inventory.
- The Super Admin navigation now links to the notification failure review page. The header no longer hardcodes the environment label as “Produção”; it uses the neutral “Ambiente da aplicação”.

### Still open — do not infer closure

1. Complete a repository-wide inventory of every `app/api/**/route.ts`, server action and privileged RPC, recording the guard, rate limit, input bound, audit event and failure behavior for each.
2. Review every Storage bucket's policies, including read/list/insert/update/delete paths and signed URL issuance; the orphan cleanup path alone does not establish bucket-wide safety.
3. Reconcile configuration writes (M-Pesa, feature/catalog settings, integrations and environment-backed controls) with immutable actor/before-after audit records, without persisting secret material.
4. Complete safe system-level error reporting and administrative visibility. No telemetry provider or external delivery/retry service is assumed.
5. Identify and remove or clearly label controls that are unavailable, provisional or not connected to an operational backend.
6. Obtain the deployment owner's environment-variable name inventory and verify deployment configuration through authorized provider controls; do not attempt to read or reproduce secret values.

No production migration, configuration write, secret read, deployment or merge was performed during this source review.

## T09 implementation tranche — API and Storage review (04/12/2026)

### API route inventory reviewed

The recursive repository tree contains eight App Router API route handlers:

| Route | Controls verified in source | Remaining note |
|---|---|---|
| `/api/admin/credit-purchases/[id]/proof` | Super Admin check; UUID validation; requester-owned UUID filename/path validation; private Storage object signed for 60 seconds; private/no-store redirect; 20 reads / 60 seconds | Runtime provider verification remains pending. |
| `/api/admin/financial-audit-actions` | Super Admin check; separate 60 read / 20 write limits per 60 seconds; 16 KiB declared write bound; strict identifiers/states and field lengths; reason/evidence required for terminal decisions | No separate application-level audit beyond the guarded financial-audit RPC/history. |
| `/api/admin/integrations/mpesa` | Super Admin check; 60 reads / 20 writes per 60 seconds; 16 KiB write bound; shape validation; no-store; secret values not returned | Configuration audit must be verified in the underlying Vault/RPC path. |
| `/api/admin/storage/publication-orphans` | Super Admin check; database-backed scan/cleanup limits (20 scans / 5 cleanups per window); bounded body and batch; bucket/path allowlist; fresh eligibility check; cleanup audit | The route is narrowly scoped to two buckets; it is not a general Storage administration interface. |
| `/api/ads/decision` | 30 requests / 60 seconds; 16 KiB actual and declared body bounds; schema, surface/slot validation; observability wrapper | Public/visitor endpoint; no user session required for ad selection. |
| `/api/ads/event` | 60 requests / 60 seconds; 16 KiB actual and declared body bounds; schema and campaign eligibility validation; atomic/idempotent event RPC; observability wrapper | Public/visitor endpoint; no user session required for event capture. |
| `/api/contactos` | 5 requests / 60 seconds; 16 KiB declared and streamed body limit; Zod validation; observability wrapper | Public lead intake; no user session required. |
| `/api/publicidade` | 5 requests / 60 seconds; 16 KiB actual and declared body bounds; schema and targeting limits; observability wrapper | Public lead-intake endpoint; no user session required. |

The proof-download endpoint previously had no route-level rate limit. Commit `799041431465e9acfcd265a4ec928f367550de3c` adds the independent `admin-credit-proof-read` limit (20 requests / 60 seconds), applied only after the Super Admin check. The signed URL remains short-lived and the redirect remains private/no-store.

This is a complete inventory of the eight `app/api/**/route.ts` handlers found in the current tree, not a complete inventory of every server action or database RPC. Server actions and privileged RPCs still need a separate exhaustive cross-reference.

### Storage policy evidence reviewed

- `listing-media` is explicitly configured as a **public** bucket. Its object insert/delete policies require the first folder segment to equal the authenticated user's ID. Listing attachment metadata is publicly readable; owner insert/delete policies are tied to ownership of the listing. A later migration adds a Super Admin SELECT policy and a DELETE policy restricted to objects older than 24 hours that have no matching attachment row.
- `partner-documents` is explicitly configured as **private**, with a 10 MiB size limit and a MIME allowlist. Source policies permit Super Admin read/upload and deletion only when no matching partner-document row exists. Signed-link issuance is separately audited in `partner_document_access_audit`; the audit stores actor, document/account identifiers, event type, expiry duration and timestamp, and is immutable.
- `payment-proofs` has a 10 MiB size limit and MIME allowlist in the upload-hardening migration. The admin proof route obtains a 60-second signed URL through the server-only service-role client. The bucket's complete read/insert/update/delete policy set still needs to be reconciled against its creation migration and current non-production Storage catalog.
- `publication-media` is included in the Super Admin inspection and 24-hour orphan-delete policies. Its bucket visibility and full upload/read/update/delete policy set were not established by the migrations inspected in this tranche and remain open.

No Storage policy was changed in this tranche. Public visibility for `listing-media` is intentional in the existing schema and must not be changed without an explicit product decision because published listing images depend on public delivery.

### Still open after this tranche

1. Complete a source-to-database inventory of every server action and privileged RPC, including role guard, input constraints, audit coverage and failure semantics.
2. Reconcile the complete Storage policy matrix for all buckets, especially `publication-media` and `payment-proofs`, using the actual non-production Storage catalog as well as migration history.
3. Verify configuration-write audit coverage for M-Pesa Vault settings, feature flags, catalogue rows and any remaining integration settings.
4. Complete system-level error reporting and operational review; no telemetry vendor or automatic notification retry has been introduced.
5. Verify deployment environment-variable names with the deployment owner through authorized configuration metadata; no secret values are to be read or copied.
6. Execute controlled non-production upload/download/delete tests before declaring Storage governance closed.

Validation evidence: CI run `47370477728` passed all five jobs for the proof-download rate-limit commit `799041431465e9acfcd265a4ec928f367550de3c`; CI run `47371227638` passed all five jobs for the M-Pesa before/after audit migration and its isolated PostgreSQL test (`4906369abaf5636fdbe0b53f5d8ec440f8c91ae9`); CI run `47371889723` passed all five jobs for the bounded contact JSON parser and its unit tests (`d20cbf7abd547d02de13755e283653cb22165a4e`); and CI run `47371967661` passed all five jobs for the current documentation snapshot (`0d791e5bd3d39d097e307d4460d4be0f0db54cfd`). The 16 KiB contact-body helper's unit tests, TypeScript check, lint and production build all passed. These are CI checks only; they do not substitute for non-production Supabase Storage/Vault verification.

### M-Pesa configuration audit implementation

The original M-Pesa configuration audit captured actor, environment and changed-field names, but did not retain before/after values and did not make the audit rows immutable. This tranche adds `private.mpesa_gateway_config_change_audit` through migration `20261204210000_b8_t09_mpesa_config_before_after_audit.sql`.

- An AFTER INSERT/UPDATE trigger captures the actor from `updated_by`, operation, secret-free before/after JSON snapshots, changed-field names and timestamp.
- Both Vault secret IDs are excluded from the snapshots; actual API key/public key values remain exclusively in Vault and are never copied to the audit ledger.
- The audit table has RLS enabled and all direct privileges revoked, including service_role. A trigger rejects UPDATE and DELETE, making recorded entries immutable through ordinary SQL operations.
- CI now creates an isolated PostgreSQL fixture, applies the migration and checks insert/update snapshots, actor, changed-field detection, absence of secret identifiers and rejection of update/delete mutations.
- This ledger supplements the earlier metadata-only audit table; it does not expose secret values or add an administrative read UI. Runtime verification against the actual Supabase Vault deployment remains a release gate.

The route inventory and Storage findings above remain unchanged. The proof-download rate-limit change and this audit migration are source changes only; they have not been applied to any shared or production database.

### Public contact request body bound

The public contact endpoint previously parsed JSON without a byte limit. It now uses `lib/security/request-body.ts` to reject declared or streamed bodies above 16 KiB before JSON schema validation. The helper has unit coverage for valid JSON, malformed/empty input, declared oversize and actual streamed oversize (`tests/request-body.test.ts`). This closes the request-body bound for the contact endpoint without changing its existing 5 requests / 60 seconds rate limit.

### Server-action guard review (source-level sample)

The tree contains 27 action modules under `lib/**`. A focused review of privileged and tenant-facing modules found:
- All 22 exported operations in `lib/admin/partner-institutional-actions.ts` call the shared `adminContext()`, which independently calls `getSuperAdminContext()` and redirects unless the actor is an active Super Admin.
- Account status, platform-staff status, partner access revocation, partner billing/catalogue changes, credit-purchase decisions and wallet adjustments repeat Super Admin authorization and validate identifiers/decision inputs before calling guarded RPCs.
- Business membership and invitation operations use `requireNormalAccount()`, verify ownership/management membership and use RLS-backed writes; audit-write failures are surfaced as warnings in the action result rather than silently presented as successful audit.
- Partner opportunity transitions delegate to partner-specific guarded RPCs; service checkout actions verify the authenticated user/business relationship and use guarded payment/order RPCs. Admin cancellation delegates to a privileged RPC that must retain its database-side Super Admin check.
- This is a source-level review of the named modules, not yet a complete per-export/per-RPC matrix. Remaining work includes exhaustive function-to-RPC mapping, direct-table-write audit guarantees, and a non-production verification of effective grants/RLS.

The proof-download route now also validates that the stored object path is exactly one UUID filename beneath the requester's own UUID folder, with only the accepted proof extensions. This prevents an administrator-facing signing endpoint from issuing a signed URL for an object path belonging to another user or a nested/traversal path. The path validator is covered by `tests/credit-proof-path.test.ts`.

### M-Pesa environment-variable inventory reconciliation

The source review found that `.env.example` and two older M-Pesa guides still instructed operators to set gateway credentials and routing parameters as hosting/Edge Function environment variables, while the active checkout and Sandbox Edge Function already load the configuration through `get_mpesa_gateway_runtime_config` from the private configuration table and Supabase Vault.

This inconsistency is now removed:
- `.env.example` no longer lists gateway credentials, host, ports, Origin or shortcode as Vercel/hosting variables; it explicitly directs operators to the Super Admin configuration and Vault.
- `docs/MPESA-INTEGRATION-READINESS.md` is marked as a historical snapshot and its active configuration instructions now point to the Vault-backed model.
- `docs/MPESA-SANDBOX-EDGE-TEST.md` no longer asks for duplicate `MPESA_*` Edge Function secrets or publishes a fixed MSISDN/amount/shortcode; the test tuple and routing parameters are read from the protected manual configuration.
- Supabase-managed infrastructure variables (`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`) remain Edge Function runtime dependencies; no service-role value is copied into the repository.

This reconciles the repository's declared variable names and operator documentation. It does not verify the actual Vercel/Supabase deployment environment metadata; that remains an authorised release-owner check. No secret value was read or changed.

### Route handlers outside `app/api` and Supabase Edge Function

The repository also has one route handler outside `app/api`: `app/auth/confirm/route.ts`. It delegates OTP verification/code exchange to Supabase Auth, only permits the fixed `/redefinir-password` destination (otherwise redirects to the dashboard), and upserts only the authenticated user's own profile. No separate application rate limiter is present on this callback; token verification and expiry are delegated to Supabase Auth.

The only Supabase Edge Function in the tree is `supabase/functions/mpesa-sandbox-test/index.ts`. It requires a valid Supabase user JWT plus an active Super Admin membership, loads all gateway values from the service_role-only Vault runtime RPC, hard-restricts the host/environment to Sandbox, and uses a unique test-key ledger to prevent a second C2B POST for the same configured test tuple. GET status queries are not separately rate-limited at the function layer; they are Super Admin-only and do not initiate a payment. A query-rate limit remains a possible hardening item if operational usage warrants it.

The file-level inventory of 27 `lib/**/actions.ts` modules and 94 exported async server actions is maintained in `docs/b8-t09-server-action-inventory-2026-12-04.md`. It records the principal auth boundary for each module and the remaining direct-write/RPC audit gaps. The exhaustive one-row-per-export/per-RPC matrix remains open.

### Partner advertising catalogue price-change audit

The configuration review found a direct catalogue mutation gap: `admin_update_partner_ad_product_credit_price(uuid, integer)` checked Super Admin membership but accepted no reason and created no before/after audit record. The old two-argument RPC has been removed.

Migration `20261204220000_b8_t09_partner_ad_catalog_price_audit.sql` now:
- Requires an active Super Admin, valid product ID, positive integer or null (to disable credit payment), and an 8–500 character reason.
- Locks the product row, rejects no-op changes, updates the credit price and records actor, product, previous price, new price, reason and timestamp in `partner_ad_catalog_price_audit` in the same transaction.
- Enables RLS, permits SELECT only to active Super Admins, denies direct writes to application roles and prevents UPDATE/DELETE through an immutability trigger.
- Updates the Super Admin form to require a justification and displays the latest catalogue price changes with before/after values, actor and reason.

An isolated PostgreSQL CI fixture now verifies the price transition, disabling transition, actor/reason capture, restricted table grants, immutable history and rejection of a non-Super-Admin caller. This migration has not been applied to a shared or production database.

### Partner business/wallet association audit

A second catalogue-adjacent configuration write was found in `admin_link_partner_business`: the function already required an active Super Admin and the partner-account lifecycle trigger captured before/after state, but the action did not require an operator reason, so the audit trigger fell back to a generic message.

Migration `20261204230000_b8_t09_partner_business_link_reason.sql` replaces the two-argument RPC with a three-argument version, requires an 8–500 character reason, locks the partner-account row, rejects no-op changes and sets the transaction-local audit reason before updating the association. The existing immutable `partner_relationship_audit` trigger then captures actor, before/after state and the actual reason in the same transaction. The Super Admin form now requires the reason. An isolated PostgreSQL CI fixture verifies the audit record, short-reason rejection, no-op rejection, non-Super-Admin denial and removal of the legacy RPC signature.

The M-Pesa audit is now operationally reviewable: `admin_list_mpesa_gateway_config_changes` returns at most 100 entries to active Super Admins, the API GET returns the latest 30, and the configuration page displays actor, timestamp, changed fields and secret-free before/after snapshots. A follow-up trigger change also records `api_key` / `public_key` rotation flags by comparing Vault secret identifiers internally, while keeping those identifiers and all credential values out of the audit snapshots and browser response. CI verifies the read-RPC role guard and that a Vault key rotation is represented only by a changed-field flag.

### Live Supabase verification — read-only snapshot (04/12/2026)

The connected Supabase project `MozEmpresas` (`zikjvjzbbfzrelbkaaci`) is `ACTIVE_HEALTHY`, PostgreSQL 17.6.1. The following checks were run read-only against the live project; no SQL mutation, migration application, credential read, or configuration write was performed.

**Live Storage bucket catalogue**

| Bucket | Public | Size limit | Effective object policies observed |
|---|---:|---:|---|
| `listing-media` | Yes | 10 MiB | Authenticated upload/delete restricted to first path segment = `auth.uid()`. Public downloads are expected because the bucket is public. |
| `publication-media` | Yes | 10 MiB | Authenticated upload/delete restricted to first path segment = `auth.uid()`. Public downloads are expected because the bucket is public. |
| `partner-documents` | No | 10 MiB | Active Super Admin read/upload; Super Admin delete only for objects without a matching `partner_documents.storage_path`. |
| `payment-proofs` | No | 10 MiB | Authenticated read/upload restricted to the requester's UUID folder. No authenticated update/delete policy was present in the live policy catalogue. |

The live bucket MIME allowlists were also read and match the repository's intended formats: image/document types for listing and publication media, PDF/Office/image for partner documents, and image/PDF for payment proofs. No object names, file contents, signed URLs or credentials were queried.

**Storage governance discrepancy to reconcile before release**

The live catalogue does not yet contain the new B8 T04 Super Admin Storage inspection/delete policies for `publication-media` and `listing-media`. Those policies are defined in branch migration `20261204160000_b8_t04_publication_orphan_reconciliation.sql`; the migration is not applied to the live project. The branch API's cleanup route uses the authenticated Super Admin Supabase client and expects those policies to permit bounded orphan deletion. Therefore the branch implementation must not be treated as operational in the live project until the migration is applied in the approved non-production/release process and verified. The existing public-bucket status is intentional; public delivery bypasses object SELECT RLS for public buckets, while upload/delete remain owner-scoped.

**Live migration state**

The latest migration recorded by the live project is `20261128140808_f415_harden_bank_transfer_confirmation_search_path`. All B8 migrations dated 04/12/2026 remain branch-only. This confirms that the new notification ledger, configuration audit tables/RPCs, catalogue audit and partner-link reason changes are not yet present in the live schema.

**Live Supabase security advisor snapshot**

- Security advisor check completed with **0 critical findings**.
- Warning findings include 4 anonymous-executable `SECURITY DEFINER` functions and 64 authenticated-executable `SECURITY DEFINER` functions. The four anonymous functions are `get_ad_decision`, `home_ad_slots`, `partner_access_validate` and `record_ad_interest`. The first/last are called by the rate-limited advertising API route but are also directly callable via PostgREST; direct RPC calls can bypass route-level limits. This needs explicit abuse-control review, not blanket revocation, because these functions support public advertising.
- The authenticated-executable set includes privileged RPCs that have their own active Super Admin checks, as well as tenant helper functions that scope data through `current_partner_account_id()`. Advisor warnings are not by themselves proof of an authorization bypass. The live function-source review confirmed active Super Admin checks in the reviewed admin operations; a full per-function grant/guard audit remains open.
- Auth leaked-password protection is disabled in the live project. This is an account-level security setting and has not been changed in this code tranche; the project owner should decide whether to enable it.

**Live migration drift and pending branch changes**

The live project still exposes the old two-argument `admin_link_partner_business(uuid,uuid)` and old two-argument `admin_update_partner_ad_product_credit_price(uuid,integer)` RPCs, whereas the branch replaces them with reasoned signatures and immutable audit records. The live M-Pesa save RPC also remains the original three-argument signature until the new reason-enforcement migration is applied. Do not run the new branch UI against the live schema before the corresponding migrations are approved and applied; the updated app calls the new signatures.

### M-Pesa configuration reason control

Migration `20261204260000_b8_t09_mpesa_configuration_reason.sql` moves the original Vault-writing RPC into the private schema, exposes only a Super Admin-guarded wrapper requiring an 8–500 character reason, and records that reason alongside the immutable redacted before/after audit. The Super Admin configuration page now requires and displays the reason. The trigger blocks any configuration write that lacks the transaction-local reason. CI covers the wrapper's reason check, removal of the old public RPC signature, Vault rotation flags, audit visibility and immutability. This is branch-only until the release owner approves the migration.

**Important correction from the live database check:** the live project currently has none of the M-Pesa manual-configuration objects: `private.mpesa_gateway_config`, `private.mpesa_gateway_config_audit`, `private.mpesa_gateway_config_change_audit`, `admin_get_mpesa_gateway_config()`, `admin_save_mpesa_gateway_config(...)` or `get_mpesa_gateway_runtime_config()` all resolve as absent. Therefore the Vault-backed manual configuration model is implemented in repository source/migrations but is **not yet deployed to the connected live Supabase project**. Credential-presence flags and current configured environment could not be verified because the configuration table does not exist there. This supersedes any wording above that could imply the live project already uses the manual configuration flow. The deployment owner must apply the prerequisite `20261129210000_mpesa_vault_manual_configuration.sql` and subsequent approved migrations through the release process before the manual configuration UI/Edge Function can operate against that project.


## Live Supabase grant reconciliation — 07/12/2026 (read-only)

Project metadata identifies the linked active project as `MozEmpresas`. The following checks were read-only; no DDL, DML, migration, configuration write or secret read was performed.

- The live `public.get_ad_decision(text, uuid, text, text, jsonb)` and `public.record_ad_interest(text, uuid, text[], jsonb)` functions are `SECURITY DEFINER`, use `search_path=public, pg_temp`, and currently grant EXECUTE to `anon`, `authenticated` and `service_role`.
- The live definitions update visitor profile state and select/score eligible advertising campaigns. They do not consume the HTTP route rate-limit counters internally. Therefore, callers able to invoke PostgREST RPC directly can bypass the per-IP limits enforced by `/api/ads/decision` and `/api/ads/event`. This is a confirmed direct-RPC rate-limit gap, not merely a theoretical possibility.
- The live `public.consume_public_rate_limit(text, integer, integer)` helper is `SECURITY DEFINER`, validates a 64-character lowercase SHA-256 key and bounded limit/window values, and is executable only by `postgres` and `service_role`. The underlying `public_rate_limits` table has RLS enabled and no direct policies. This helper can support server-controlled throttling, but its trusted caller and key construction must be designed before use in public RPCs.
- The live database function signatures are not fully aligned with the current branch migrations for some advertising administration RPCs. For example, the live `admin_transition_partner_ad_campaign` currently has the older two-argument signature, while the branch migration defines the reason-required three-argument signature. This is consistent with the recorded migration lag; branch code must not be treated as live until an approved non-production migration rollout and verification.

### Required implementation decision

The public advertising decision/interest RPCs must not remain an unbounded alternate entry point around HTTP rate limiting. The implementation tranche must choose and test a server-mediated execution model (including service-role identity attribution and function grants) or a database-native throttle that cannot be bypassed by direct RPC callers. Do not simply revoke `anon` or `authenticated` grants until the application path has been changed and validated. The actual linked database remains unchanged; this item is still open.


## Public advertising RPC containment — 07/12/2026

The live Supabase grant review confirmed that `get_ad_decision(text,uuid,text,text,jsonb)` and `record_ad_interest(text,uuid,text[],jsonb)` were executable by `anon` and `authenticated`, allowing direct PostgREST calls that bypassed the IP rate limits in `/api/ads/decision`.

The branch now closes that bypass in two coordinated changes:

- `app/api/ads/decision/route.ts` validates the caller session first, obtains the authenticated user from Supabase Auth, enforces the existing 30 requests / 60 seconds route limit, and invokes both RPCs through the server-only service-role client. If that client is unavailable, the route fails closed.
- Migration `20261207140000_b8_t09_private_ad_decision_rpcs.sql` revokes execution of both RPCs from `public`, `anon` and `authenticated`, granting execution only to `service_role`. The public read-only slot catalogue remains unchanged.

The RPC arguments' user ID is populated only from the verified session; the request body cannot supply or override it. The migration has not been applied to the linked Supabase project. Existing browser/client code must be verified against this new server-mediated boundary before non-production rollout; no live permission changes were made.

### Validation gate

CI must apply the migration in its isolated PostgreSQL environment and confirm that public roles no longer have EXECUTE while `service_role` retains it. A non-production end-to-end test must then verify that the public route continues to return decisions, unauthenticated visitors remain supported, authenticated identity is preserved, and direct PostgREST calls are denied. Until both pass, this subtask remains implementation-complete but rollout-unverified.


## Live Storage policy matrix — 07/12/2026 (read-only)

The linked active Supabase project was queried directly for `storage.buckets` and `pg_policies` on `storage.objects`. No Storage policy or bucket setting was changed.

| Bucket | Public | Authenticated SELECT | INSERT | UPDATE | DELETE | Notes |
|---|---:|---|---|---|---|---|
| `listing-media` | Yes | No explicit object SELECT policy (public delivery is enabled by bucket setting) | Owner folder must equal `auth.uid()` | No policy found | Owner folder must equal `auth.uid()` | 10 MiB; images, PDF, Word and Excel MIME types. |
| `publication-media` | Yes | No explicit object SELECT policy (public delivery is enabled by bucket setting) | Owner folder must equal `auth.uid()` | No policy found | Owner folder must equal `auth.uid()` | 10 MiB; broader document/presentation/text MIME allowlist. |
| `partner-documents` | No | Super Admin only | Super Admin only; first folder segment must resemble UUID | No policy found | Super Admin only, and only when no matching `partner_documents.storage_path` row exists | 10 MiB; private documents. Signed-link access audit is a separate application-level control. |
| `payment-proofs` | No | Owner folder must equal `auth.uid()` | Owner folder must equal `auth.uid()` | No policy found | No policy found | 10 MiB; image/PDF MIME types. Super Admin proof viewing is server-side via service-role signed URL, not a Storage SELECT policy. |

### Assessment

- No bucket currently has an authenticated UPDATE policy. This is a restrictive default, not a missing privilege to be added automatically.
- Private payment proofs have no client DELETE policy. Deletion/reconciliation must remain a controlled server-side operation with audit and eligibility checks; do not add broad user deletion.
- Partner-document DELETE is constrained to unreferenced objects and Super Admin. The cleanup policy's row-existence condition is the critical safety boundary and must be tested in a non-production project before rollout.
- Public buckets intentionally expose object delivery. Owner-folder INSERT/DELETE policies do not make public object contents private. Do not change public visibility without confirming all listing/publication rendering dependencies.
- No explicit SELECT policies were found for the two public buckets. Supabase public-bucket delivery bypasses object SELECT RLS for public downloads; authenticated listing/publication metadata policies are separate from object policies.
- The live policy catalogue is not proof that the branch's newer orphan-cleanup migrations have been applied. The linked database migration history remains behind the B8 branch.

This read-only matrix closes the evidence-gathering portion of the Storage review. It does not close the non-production upload/download/delete tests, branch migration validation, or operational approval.


### Identity-preserving server wrapper refinement — 07/12/2026

The server-mediated advertising boundary now uses dedicated `get_ad_decision_server` and `record_ad_interest_server` SECURITY DEFINER wrappers. This is necessary because the original decision/interest functions derive the visitor's authenticated identity through `auth.uid()`; a service-role client alone would otherwise make authenticated requests appear anonymous. The wrappers set the transaction-local JWT subject from the user ID obtained by the route's verified `auth.getUser()` call, then invoke the internal routines. The internal routines have no EXECUTE grant for `public`, `anon`, `authenticated` or `service_role`; only the two wrappers are executable by `service_role`. The wrapper's search path is fixed to `pg_catalog, public, auth, pg_temp`.

An isolated PostgreSQL fixture and verification script now assert that the internal RPCs are not directly executable by any API role, wrappers are executable only by `service_role`, and the PUBLIC pseudo-role has no EXECUTE grant. The CI migration-hardening job applies the migration and runs these assertions. A non-production Supabase end-to-end check remains required before rollout.


## Complete live `anon` EXECUTE inventory — 07/12/2026 (read-only)

The linked database was queried for every function in schema `public` on which role `anon` currently has EXECUTE. Eight functions were returned:

| Function | SECURITY DEFINER | Assessment |
|---|---:|---|
| `get_ad_decision` | Yes | Stateful ad selection; identified as an HTTP rate-limit bypass. Branch migration now revokes direct execution and provides a service-role-only wrapper. Live database remains unchanged pending approved migration. |
| `record_ad_interest` | Yes | Stateful visitor preference write; same bypass and same branch remediation as above. |
| `home_ad_slots` | Yes | Read-only public catalogue of at most two currently active home campaigns; public delivery is an intentional product surface. |
| `partner_access_validate(text)` | Yes | Public token-claim validation; accepts only a 64-character lowercase hex token hash and returns the pending grant email/expiry. The hash is a secret-derived lookup value. Retain public access for the claim flow, but add/verify rate limiting at its public entry point and avoid exposing raw tokens or hashes in logs. |
| `partner_relationship_action_history_immutable_f365()` | No | Trigger-only function; not a callable business RPC. Branch migration revokes direct API-role grants. |
| `prevent_partner_ad_adjustment_mutation()` | No | Trigger-only function; branch migration revokes direct API-role grants. |
| `prevent_platform_service_adjustment_mutation()` | No | Trigger-only function; branch migration revokes direct API-role grants. |
| `validate_ad_delivery_campaign_reference()` | No | Trigger-only function; branch migration revokes direct API-role grants. |

The four trigger functions are attached to table operations and do not require direct API-role EXECUTE grants for normal trigger execution. The new isolated CI fixture verifies that no API role retains direct execution on them. The public `home_ad_slots` and `partner_access_validate` functions are intentionally retained for separate product reasons and are not covered by the ad-decision RPC revocation.

### Remaining public RPC follow-up

The partner access token-claim entry point remains the only other public SECURITY DEFINER function in this live inventory. Its 64-hex token-hash requirement reduces guessing feasibility but does not replace request throttling. The next source review must locate its exact route/server-action caller, confirm rate limits and failure behavior, and then decide whether the same server-mediated pattern is required. No live grant was changed.


### Anonymous visitor compatibility and identity verification

The decision route now treats Supabase's explicit `AuthSessionMissingError` as an anonymous visitor rather than returning an internal error. Any authenticated identity is still obtained only from `auth.getUser()`; other Auth errors fail closed. The verified user ID is passed to the service-role wrapper, while a missing session passes `NULL`. The request body cannot choose the user ID. This preserves public advertising delivery while preventing direct RPC invocation from bypassing the route's trusted-IP rate limit.

## Partner invitation token validation — server boundary

- The invitation activation page previously called `partner_access_validate(text)` directly with the anonymous browser session. This exposed a public `SECURITY DEFINER` lookup endpoint and allowed callers to bypass application-level throttling.
- The activation page and the activation server action now apply separate trusted-proxy IP limits (20 page validations/minute and 10 activation submissions/minute), fail closed when the configured proxy address or rate-limit backend is unavailable, and call the validator only through a server-only service-role client.
- Migration `20261207150000_b8_t09_partner_access_server_validation.sql` revokes EXECUTE from `PUBLIC`, `anon` and `authenticated`, retaining only `service_role`. The validator's token-hash format, pending-state, expiry handling and email-return behaviour are unchanged.
- The page now distinguishes temporary validation/rate-limit unavailability from an invalid or expired link; it does not reveal the invitee email unless server validation succeeds.
- Isolated PostgreSQL CI fixture and privilege/runtime verification were added. The migration has not been applied to the connected Supabase project; live grants therefore remain unchanged until an approved non-production migration run.
