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
| `partner_access_validate(text)` | Yes | Public token-claim validation was identified as a rate-limit bypass. Branch migration now restricts EXECUTE to `service_role`; the activation page and server action call it through a server-only client after trusted-proxy throttling. The live database remains unchanged pending approved migration. |
| `partner_relationship_action_history_immutable_f365()` | No | Trigger-only function; not a callable business RPC. Branch migration revokes direct API-role grants. |
| `prevent_partner_ad_adjustment_mutation()` | No | Trigger-only function; branch migration revokes direct API-role grants. |
| `prevent_platform_service_adjustment_mutation()` | No | Trigger-only function; branch migration revokes direct API-role grants. |
| `validate_ad_delivery_campaign_reference()` | No | Trigger-only function; branch migration revokes direct API-role grants. |

The four trigger functions are attached to table operations and do not require direct API-role EXECUTE grants for normal trigger execution. The new isolated CI fixture verifies that no API role retains direct execution on them. The public `home_ad_slots` function is intentionally retained as a read-only catalogue. `partner_access_validate` is no longer intended to remain public; its branch migration restricts it to the server role.

### Partner access validation remediation

The activation page and `activatePartnerAccess` server action are the exact callers. Both now apply independent trusted-proxy IP limits (20 page validations/minute and 10 activation submissions/minute), fail closed when throttling or the server-only admin client is unavailable, and never accept a user ID from the browser. The raw invite token is SHA-256 hashed server-side before calling the validator. Migration `20261207150000_b8_t09_partner_access_server_validation.sql` replaces the validator with a column-qualified expiry implementation and revokes EXECUTE from `PUBLIC`, `anon` and `authenticated`, retaining only `service_role`. Isolated CI checks the grants and valid/unknown/expired token paths. No live grant was changed.


### Anonymous visitor compatibility and identity verification

The decision route now treats Supabase's explicit `AuthSessionMissingError` as an anonymous visitor rather than returning an internal error. Any authenticated identity is still obtained only from `auth.getUser()`; other Auth errors fail closed. The verified user ID is passed to the service-role wrapper, while a missing session passes `NULL`. The request body cannot choose the user ID. This preserves public advertising delivery while preventing direct RPC invocation from bypassing the route's trusted-IP rate limit.

## Partner invitation token validation — server boundary

- The invitation activation page previously called `partner_access_validate(text)` directly with the anonymous browser session. This exposed a public `SECURITY DEFINER` lookup endpoint and allowed callers to bypass application-level throttling.
- The activation page and the activation server action now apply separate trusted-proxy IP limits (20 page validations/minute and 10 activation submissions/minute), fail closed when the configured proxy address or rate-limit backend is unavailable, and call the validator only through a server-only service-role client.
- Migration `20261207150000_b8_t09_partner_access_server_validation.sql` revokes EXECUTE from `PUBLIC`, `anon` and `authenticated`, retaining only `service_role`. The validator's token-hash format, pending-state, expiry handling and email-return behaviour are unchanged.
- The page now distinguishes temporary validation/rate-limit unavailability from an invalid or expired link; it does not reveal the invitee email unless server validation succeeds.
- Isolated PostgreSQL CI fixture and privilege/runtime verification were added. The migration has not been applied to the connected Supabase project; live grants therefore remain unchanged until an approved non-production migration run.

## Live SECURITY DEFINER RPC matrix and API route review — 07/12/2026 (read-only)

A read-only query of the connected Supabase project found 64 SECURITY DEFINER functions in public executable by authenticated. Source inspection classified 62 as having explicit identity or tenant-scope logic in their bodies. The two functions without an obvious identity marker are:
- home_ad_slots(): intentional public read-only catalogue, limited to currently active home placements.
- partner_access_validate(text): token-based lookup, now remediated on the branch with a server-only grant boundary and throttled server callers. The live grant remains public until an approved migration is applied.

The other authenticated-callable functions were checked at source level for their principal access boundary:
- Super Admin operations check auth.uid() against an active platform_members row with role super_admin, or call the equivalent is_super_admin() helper.
- Partner operations derive the account from current_partner_account_id() or a related membership helper; the caller cannot supply an arbitrary account context.
- Business ad metrics scope results to the authenticated owner or a permitted business member.
- Partner ad metrics scope results to current_partner_account_id().
- Stateful financial and campaign operations use row locks and/or idempotency/concurrency controls where required by their operation. Read-only reconciliation/report RPCs do not require row locks.

The SECURITY DEFINER functions also have explicit function-level search_path settings. This source review is not a substitute for per-function adversarial testing or verification of every referenced table's RLS.

### API route matrix

| Route | Guard and throttle | Input / persistence boundary |
|---|---|---|
| GET /api/admin/credit-purchases/[id]/proof | Super Admin; 20/min | UUID check; verifies proof path belongs to requester; private bucket; 60-second signed URL; private no-store response. |
| GET,POST /api/admin/financial-audit-actions | Super Admin; 60 reads/min, 20 writes/min | 32-hex issue key, enumerated states, 16 KiB POST body, bounded note/evidence fields, required resolution evidence; guarded audit RPCs. |
| GET,PUT /api/admin/integrations/mpesa | Super Admin; 60 reads/min, 20 writes/min | 16 KiB JSON cap, object validation, configuration RPCs with reasoned/immutable audit; no secret values returned by the route. |
| GET,POST /api/admin/storage/publication-orphans | Super Admin; database-backed 20 scans/min, 5 cleanups/min | Allowlisted buckets and strict paths; 500 scan/100 delete bounds; second eligibility scan; Storage policy repeats age/no-reference checks; request and result audit. |
| POST /api/ads/decision | Public endpoint; 30/min | 16 KiB cap; Zod surface/slot/context validation; authenticated identity only from auth.getUser(); decision and interest RPCs called via server-only wrappers. |
| POST /api/ads/event | Public endpoint; 60/min | 16 KiB cap; Zod event validation; campaign eligibility rechecked; event persistence uses the server database connection or service-role client and an atomic/deduplicated RPC. |
| POST /api/contactos | Public endpoint; 5/min | 16 KiB bounded JSON; Zod field bounds; inserts only the validated contact-message fields. Anti-spam controls beyond rate limiting remain a product/security decision. |
| POST /api/publicidade | Public endpoint; 5/min | 16 KiB cap; Zod validation, HTTPS-only creative links, valid surface/slot pair, at most 20 targeting values per field; business association derived from authenticated ownership/membership; validated lead inserted server-side. Additional anti-spam controls remain a product/security decision. |

The route-level limits use the shared trusted-proxy-aware rate limiter and fail closed when its backend is unavailable. The Storage orphan endpoint uses a separate database-backed limiter. The public contact and advertising-intake endpoints are intentionally public lead forms; their remaining risk is automated spam rather than privilege escalation.

### Validation status and rollout boundary

- CI run 47833882620 for code HEAD `fd99989839e189b1d9b4b06649d113b078f2c481` completed successfully. All five jobs passed: validate, migration-hardening, advertising-lifecycle, advertising-bank-transfer-lifecycle, and advertising-event-atomicity. The documentation-only action-inventory update was committed afterwards.
- The connected Supabase project was queried read-only. The branch migrations for the ad RPC wrappers and partner invite validator have not been applied there; live direct grants remain unchanged.
- No live migration, production configuration write, merge or deployment was performed.
- Remaining T09 closure gates include non-production execution of the full migration chain, per-action/RPC adversarial tests, complete Storage bucket upload/download/delete tests, and owner-authorized environment/Vault metadata verification without reading secret values.


## Business membership privilege and audit hardening — 07/12/2026

Read-only inspection of the connected database identified two gaps in the direct-write boundary: the business-member UPDATE policy scoped the business but did not make member identity immutable or block direct owner promotion; the owner-managed business-invitation policy did not constrain the invitation role. The application actions already excluded owner assignment, but direct PostgREST writes could bypass those UI checks.

Migration 20261207160000_b8_t09_business_access_invariants_and_atomic_audit.sql adds database triggers that:
- prevent changing business_members.id, business_id or user_id;
- prevent ordinary authenticated users from creating, promoting, demoting or deleting owner memberships; initial self-owner membership remains allowed only when the caller is the recorded business owner;
- permit the existing Super Admin ownership-transfer SECURITY DEFINER path only when its effective database role is postgres and the JWT actor is an active Super Admin;
- restrict invitation roles to admin/operator/member/viewer, keeping ownership transfer outside the invitation flow;
- write ROLE_CHANGED, ACCESS_REVOKED and INVITE_SENT into access_audit_log in the same database transaction as the originating mutation.

The access and invitation server actions no longer issue a separate audit insert. A trigger audit failure now aborts the underlying write instead of leaving a successful but unaudited mutation. The isolated PostgreSQL fixture passed the privilege escalation, immutable identity, owner deletion, owner invitation, audit event and privileged ownership-transfer assertions.

CI run 47833882620 passed all five jobs, including the new dedicated business-access invariant and transactional-audit step. The connected Supabase database remains read-only in this tranche: the new migration has not been applied there, and no production grants or policies were changed.


### Ownership-field enforcement added after direct RLS review

The live businesses table has multiple permissive UPDATE policies. The manager policy constrains the row to a managed business but does not constrain the owner_id column; an ordinary business admin could therefore attempt to change ownership through direct PostgREST update, bypassing the reasoned Super Admin transfer RPC. The listings manager policy similarly did not freeze owner_id during listing edits.

The B8-T09 migration now adds BEFORE UPDATE triggers that require business owner changes to pass through the existing Super Admin SECURITY DEFINER transfer function (effective database owner postgres plus active Super Admin JWT). Listing owner_id is immutable after creation. The isolated fixture verifies that direct authenticated changes fail while the privileged business ownership-transfer path succeeds. The migration remains unapplied to the connected Supabase database.

## Commerce order write-boundary hardening — 07/12/2026

A read-only review of the connected Supabase policies found that the buyer and seller UPDATE policies scoped rows but did not restrict the columns a caller could change. In particular, a buyer-side direct PostgREST update could attempt to alter totals or payment fields, while seller-side direct updates could bypass the transition RPC's state-machine checks. The table also permitted buyer INSERTs even though the application creates orders through `create_commerce_order`.

The connected database's function inventory showed three application write RPCs touching `commerce_orders`: `create_commerce_order`, `transition_commerce_order` and `update_commerce_order_progress`. The latter two are SECURITY INVOKER and contain their own actor/tenant checks; the server action module uses these RPCs rather than direct table updates.

Migration `20261207170000_b8_t09_commerce_order_rpc_boundary.sql` adds a BEFORE INSERT/UPDATE trigger requiring a transaction-local operation marker set only inside the validated RPC flow:
- `create_commerce_order` marks its insert after validating the listing, buyer and optional buyer-business membership.
- `transition_commerce_order` marks its status update only after validating buyer/seller identity and the permitted state transition.
- `update_commerce_order_progress` marks payment/fulfilment changes only after validating seller membership and the allowed payment/fulfilment values.
- Direct table INSERT/UPDATE attempts without the marker are rejected. The trigger also checks that each marked operation changes only its permitted field set, protecting order identity, currency, totals, notes and creation timestamp.

The marker is transaction-local and is not accepted from request payloads. The isolated PostgreSQL CI fixture tests direct insert and financial/status mutation denial while exercising the existing validated creation, transition and progress RPC paths. This migration is branch-only and has not been applied to the connected Supabase project.

## Notification inbox integrity — 07/12/2026

The live `notifications` policies allow a recipient to update their own row, while the application only needs to set `read_at`. Without a column-level database guard, a recipient could also rewrite the notification title, body, type or resource destination, creating misleading inbox content.

Migration `20261207180000_b8_t09_notification_content_immutability.sql` adds a BEFORE UPDATE guard that makes notification identity, recipient, content, resource reference and creation timestamp immutable. A recipient may acknowledge an unread notification once by setting `read_at`; reversing an acknowledgement or supplying an implausible timestamp is rejected. The existing mark-one and mark-all actions remain compatible because both update only `read_at`.

An isolated PostgreSQL fixture verifies content tampering and read-state reversal are denied while a valid read acknowledgement succeeds. The migration is branch-only and has not been applied to the connected Supabase project.

## Public advertising-request intake boundary — 07/12/2026

The live database had an INSERT policy on `advertising_requests` for both `anon` and `authenticated` with an unconditional check. However, the read-only table-grant inventory showed that neither role currently has the INSERT table privilege; therefore the policy alone did not make direct PostgREST insertion effective at the time of review. The public form submits to `POST /api/publicidade`, where the server applies a shared rate limit (5 requests per 60 seconds), a 16 KiB body limit, Zod validation, placement/date/URL checks and bounded audience-target parsing before inserting through the server-side PostgreSQL client or service-role client.

The unconditional policy was a latent exposure if INSERT privileges were later restored, so it is removed as defence in depth. Migration `20261207190000_b8_t09_advertising_request_server_boundary.sql` removes the public INSERT policy and revokes INSERT from `PUBLIC`, `anon` and `authenticated`, while retaining service-role INSERT for the bounded API endpoint. No public form behaviour is changed: the existing API route already uses a server-side connection for persistence.

An isolated PostgreSQL CI fixture verifies anonymous and authenticated direct INSERT denial and service-role INSERT success. The migration is branch-only and has not been applied to the connected Supabase project.

## Opportunity author and tenant identity guard — 07/12/2026

The live RLS policy for partner-account managers allows editing opportunities belonging to their current account. The policy checks that the row remains in the caller's active partner account, but does not freeze the original `owner_id`. This allowed a manager with ordinary opportunity-edit access to rewrite the author identity while retaining the partner account scope.

Migration `20261207200000_b8_t09_opportunity_identity_guard.sql` adds a database trigger making `id`, `owner_id`, `partner_account_id` and `created_at` immutable after insertion. Normal edits to title, description, dates and status remain available under the existing RLS rules. This is an integrity guard, not a replacement for the existing partner-role and tenant policies.

The isolated PostgreSQL CI fixture verifies that content/status edits remain possible while author and partner-account reassignment are rejected. The migration is branch-only and has not been applied to the connected Supabase project.

## Credit purchase request creation policy — 07/12/2026

The connected database has RLS enabled on `credit_purchase_requests` and an authenticated INSERT table grant, but the live policy inventory contains only the SELECT policy. The current `requestCreditPurchase` server action still inserts through the authenticated Supabase client after checking business authority, package activity, price and credit volume. Without an INSERT policy, the database rejects that application write despite the UI and action path being present.

Migration `20261207210000_b8_t09_credit_purchase_request_insert_policy.sql` restores this path with a restrictive INSERT policy:
- requester identity must equal `auth.uid()`;
- the business must be active and owned by the requester or managed by an owner/admin/operator membership;
- package must be active and amount/credit volume must match the current catalogue;
- M-Pesa requests must start in `PAYMENT_PENDING` without a proof path;
- bank-transfer requests must start in `REQUESTED` and reference an existing `payment-proofs` object owned by the same user;
- payment reference and notes are bounded by their expected format/length;
- the initial request cannot inject a provider transaction ID or payment-confirmation timestamp, and caller-supplied creation/update timestamps must equal the transaction timestamp, preventing backdating around the 24-hour bank-transfer confirmation window.

Existing write lockdown remains: authenticated users cannot update purchase requests, and state/credit decisions continue through the Super Admin and payment callback RPCs. The isolated PostgreSQL fixture exercises valid owner and manager submissions plus rejection of forged prices, unauthorized businesses, inactive packages and missing or unowned proof objects. The migration is branch-only and has not been applied to the connected Supabase project.

## Direct table grants, private attachment metadata and payer settings — 07/12/2026

A read-only query of the connected database's effective grants and RLS policies found that several tables carried broader table privileges than their application workflows require. RLS prevented some of these operations, but relying on the absence of a permissive policy while retaining broad INSERT/UPDATE/DELETE/TRUNCATE/TRIGGER grants is unnecessary exposure and complicates future policy changes.

Migration `20261207220000_b8_t09_least_privilege_and_private_attachment_reads.sql` removes the broad `PUBLIC`, `anon` and `authenticated` table grants from the reviewed tables, then restores only the operations used by the application:
- `listing_attachments`: anonymous SELECT; authenticated SELECT/INSERT/DELETE; no direct UPDATE.
- `business_portfolio_media`: anonymous SELECT; authenticated SELECT/INSERT/UPDATE/DELETE.
- `commerce_orders`: authenticated SELECT/INSERT/UPDATE; no direct DELETE (state changes remain through guarded RPCs).
- `business_buyer_interests`: authenticated SELECT/INSERT/DELETE; no direct UPDATE.
- `credit_purchase_requests`: authenticated SELECT/INSERT only; no direct UPDATE/DELETE.
- `notifications`: authenticated SELECT/INSERT/UPDATE; no direct DELETE.
- `user_payment_settings`: authenticated SELECT/INSERT/UPDATE only; no DELETE, TRUNCATE, TRIGGER or REFERENCES privilege.

The same migration replaces the unconditional public listing-attachment metadata policy. Anonymous users can now read metadata only when its listing is published. Authenticated owners and business owner/admin/operator members can additionally read attachments belonging to their own draft listings. The `listing-media` bucket remains public because public delivery is part of the existing product design; this migration does not change bucket visibility or the direct public-object URL model.

The payer-settings trigger makes `user_id` and `created_at` immutable and controls `created_at`/`updated_at` on insert/update at the database layer. The account action remains compatible: it can upsert the user's own M-Pesa number, while the database controls timestamps.

Isolated PostgreSQL CI fixtures now check the effective grants, anonymous visibility of published versus draft attachment metadata, owner/operator draft visibility, and payer-settings identity/timestamp protection. These changes are branch-only and have not been applied to the connected Supabase project.

### Credit-purchase migration repair

The first CI run after adding the credit-purchase INSERT policy exposed a malformed SQL migration (the policy text had been duplicated and the proof-path regular expression was truncated during sequential edits). The migration was rewritten as one complete definition and the proof filename pattern now uses a bracketed literal dot, avoiding psql meta-command parsing. CI run 47868434004 passed all five jobs, including the credit-purchase fixture. A subsequent CI run adds the new least-privilege/attachment privacy fixture; that additional validation remains in progress. No live migration was attempted.

## Payment-proof upload rollback and orphan deletion — 07/12/2026

The credit-purchase action uploads a bank-transfer proof before inserting the `credit_purchase_requests` row. If the database insert fails, the action attempts to remove the just-uploaded object. The live `storage.objects` policy inventory had SELECT and INSERT policies for the user's own `payment-proofs` folder, but no DELETE policy. Consequently, this rollback could fail and leave an unreferenced proof object behind.

Migration `20261207230000_b8_t09_payment_proof_orphan_cleanup.sql` adds an authenticated DELETE policy restricted to:
- the private `payment-proofs` bucket;
- the first folder segment matching the current user's `auth.uid()`;
- objects that are not referenced by any `credit_purchase_requests.proof_path`.

The existing request read policy makes the caller's own referenced proof visible to the anti-orphan check. The new policy does not allow deletion of another user's object or of proof evidence already attached to a purchase request. A dedicated isolated PostgreSQL fixture tests all three cases. The migration is branch-only; no Storage policy was changed in the connected Supabase project.

The broad Storage table grants were also recorded as a review finding: `anon` and `authenticated` have table-level DML grants on `storage.objects`, while the effective object operations are constrained by bucket-specific RLS policies. No global Storage grant change is made here because other buckets and upload flows require their own verified policy matrix.

## Advertising telemetry write boundary — 07/12/2026

A read-only review of the live RLS and grants found legacy direct-write paths on `ad_delivery_events`, `ad_impressions`, `ad_interest_events` and `ad_visitor_profiles`. The most permissive cases allowed anonymous INSERT/UPDATE on impression rows and visitor-profile rows where `user_id IS NULL`. These table policies bypass the rate-limited ad API routes and can falsify impression/interest data.

The current branch's public-ad component sends decisions and clicks only to `/api/ads/decision` and `/api/ads/event`. Those routes use the server-only ad-decision/interest wrappers and the server-side `record_ad_delivery_event_f370` routine. The legacy direct table policies are therefore no longer needed by the client.

Migration `20261207240000_b8_t09_ad_telemetry_server_only.sql` drops the legacy public INSERT/UPDATE policies and revokes direct table privileges from `PUBLIC`, `anon` and `authenticated` on the four internal telemetry tables. The server-side SECURITY DEFINER routines remain the write path. `platform_conversion_events` is intentionally different: the client tracker still inserts conversion events, so INSERT is retained while UPDATE/DELETE/TRUNCATE/TRIGGER/REFERENCES are revoked from client roles.

The isolated PostgreSQL fixture verifies that API roles cannot directly write ad impressions, interests, visitor profiles or delivery events; the service-role-only definer test path still records delivery/profile events; and anonymous conversion-event INSERT remains functional. The migration is branch-only and has not been applied to the connected Supabase project.

## Audit ledger table privilege hardening — 07/12/2026

The live privilege inventory found broad authenticated table grants on three audit ledgers:
- `partner_relationship_audit` had authenticated INSERT/UPDATE/DELETE plus TRIGGER, REFERENCES and TRUNCATE grants. Its RLS policy only exposes rows to Super Admins and its row trigger blocks UPDATE/DELETE, but TRUNCATE bypasses both row-level policies and row triggers. This was a direct audit-history deletion path.
- `access_audit_log` had authenticated UPDATE/DELETE grants despite only SELECT and INSERT RLS policies.
- `audit_logs` had authenticated INSERT/UPDATE/DELETE grants while its only application policy was own-row SELECT.

Migration `20261207250000_b8_t09_audit_ledger_least_privilege.sql`:
- restricts `partner_relationship_audit` to SELECT for authenticated users; its existing SECURITY DEFINER capture function remains the write path;
- keeps `access_audit_log` SELECT/INSERT for the current owner-scoped RLS workflow but removes UPDATE/DELETE and other non-required table privileges;
- keeps `audit_logs` own-row SELECT while removing direct client mutation privileges.

An isolated PostgreSQL fixture verifies that Super Admin audit reads remain granted, the access-audit append path remains available under its RLS check, and direct mutation/TRUNCATE privileges are absent. The migration is branch-only and has not been applied to the connected Supabase project.

## Opportunity publication attachment visibility — 07/12/2026

The live `publication_attachments` policy allowed public SELECT with `USING (true)`, even though the metadata rows can refer to unpublished opportunities. This exposed storage paths, filenames, MIME types and sizes for draft opportunity attachments. The bucket `publication-media` remains public for published content, so this metadata policy was too broad.

Migration `20261207260000_b8_t09_publication_attachment_visibility.sql` now:
- grants anonymous users SELECT only, and only for attachments whose opportunity status is PUBLISHED;
- permits authenticated opportunity owners, active partner-account members with a current opportunity role, and active Super Admins to inspect their unpublished attachments;
- retains authenticated INSERT/DELETE for the existing owner workflow but removes direct UPDATE and all anonymous DML grants.

The isolated PostgreSQL fixture verifies public published-only visibility, owner access to personal drafts, partner-account manager access to partner drafts, Super Admin moderation access, and removal of anonymous/update privileges. The `publication-media` bucket remains public for published object delivery; this migration narrows metadata discovery and does not convert the bucket to private. No live Storage policy was changed.

## Anonymous catalogue and directory write-grant reduction — 07/12/2026

The live grant inventory showed that `anon` had INSERT/UPDATE/DELETE table privileges on public catalogue/directory tables including `business_categories`, `listing_categories`, `platform_services`, `businesses`, `listings` and `listing_media`. Their effective RLS policies provide public SELECT only; no anonymous mutation policy is part of the application workflow. The unused DML grants were therefore removed without changing public reads or authenticated business/listing management.

Migration `20261207270000_b8_t09_anonymous_catalog_read_only.sql` revokes anonymous/public INSERT/UPDATE/DELETE/TRUNCATE/TRIGGER/REFERENCES on those read-only public surfaces. It also drops the latent public INSERT policy on `advertising_requests` and removes all direct client DML grants there: public advertising leads must pass through the rate-limited `POST /api/publicidade` server endpoint.

An isolated PostgreSQL fixture verifies that anonymous SELECT remains available, anonymous mutations are not granted, authenticated business/listing management grants remain intact, and advertising-request table writes are unavailable to both anon and authenticated roles. The migration is branch-only; no live grants or policies were changed.

## Financial ledger and service-request direct write boundary — 07/12/2026

The live RLS/grant inventory found that `business_credit_wallets`, `credit_transactions`, `platform_members` and `platform_service_orders` had authenticated INSERT/UPDATE/DELETE table grants but only SELECT policies. The subscription tables also carried unused direct mutation grants; `platform_service_subscriptions` had an owner UPDATE policy capable of changing status, dates and renewal fields directly. The actual purchase, adjustment, payment and platform-staff flows use validated SECURITY DEFINER RPCs; direct table mutation is not required.

Migration `20261207280000_b8_t09_financial_and_service_request_write_boundaries.sql` removes direct client DML on the wallet, transaction, platform-member, platform-service-order and subscription tables while retaining authenticated SELECT. It removes the direct subscription UPDATE policy; verified-payment and administration RPCs remain the write path. It also removes the broad requester UPDATE policy and direct UPDATE/DELETE grants on `service_requests`. Requesters retain INSERT/SELECT for new requests and tracking; quote acceptance/decline and Super Admin quote/status/assignment changes continue through their reasoned RPCs.

The isolated PostgreSQL fixture verifies that direct financial/platform/subscription writes are denied, requesters can still create/read requests but cannot alter their state directly, and the privileged RPC path can still adjust a wallet/ledger, update a service request and activate a platform subscription. The migration is branch-only and has not been applied to the connected Supabase project.

## Buyer-interest insert-only flow compatibility — 07/12/2026

The action inventory found one compatibility issue introduced by the least-privilege reduction: `saveBuyerInterest` used `upsert`, which requires UPDATE privilege, while the table intentionally has only owner-scoped INSERT/SELECT/DELETE policies and no UPDATE policy. The previous flow could therefore fail on conflicts and depended on a privilege the product does not need.

The action now uses INSERT and treats PostgreSQL `23505` as an already-recorded interest. Migration `20261207290000_b8_t09_buyer_interest_nulls_not_distinct.sql` replaces the existing UNIQUE constraint (which owns its backing index) with a `NULLS NOT DISTINCT` UNIQUE constraint, so repeated submissions with optional NULL category/type fields are also deduplicated. The connected table had zero rows and zero duplicate groups at review time, so the index replacement has no existing duplicate data to reconcile.

A dedicated isolated PostgreSQL test confirms that duplicate nullable interests are rejected while distinct interests remain insertable, without granting client UPDATE. No live index or data change was applied.

## API route and request-body audit — 07/12/2026

The current repository contains eight `app/api/**/route.ts` handlers. The source review recorded the following request limits and controls:

| Route | Methods | Rate limit | Body / access boundary |
|---|---|---:|---|
| `/api/admin/credit-purchases/[id]/proof` | GET | 20/min | Active Super Admin; signed proof response; `no-store` |
| `/api/admin/financial-audit-actions` | GET / POST | 60/min read; 20/min write | Active Super Admin; UUID/issue-state validation; 16 KiB actual streamed body cap; `no-store` |
| `/api/admin/integrations/mpesa` | GET / PUT | 60/min read; 20/min write | Active Super Admin; 16 KiB declared and actual byte cap; JSON shape and RPC validation; `no-store` |
| `/api/admin/storage/publication-orphans` | GET / POST | 20/min scan; 5/min cleanup | Active Super Admin; database-backed limit; 16 KiB actual body cap; strict bucket/path allowlist; second eligibility scan; `no-store` |
| `/api/ads/decision` | POST | 30/min | 16 KiB streamed cap; Zod schema; verified Auth identity; service-role-only ad RPCs |
| `/api/ads/event` | POST | 60/min | 16 KiB streamed cap; Zod schema; campaign eligibility recheck; server-side event RPC |
| `/api/contactos` | POST | 5/min | 16 KiB streamed cap through `readBoundedJson`; Zod field bounds; server-side insert |
| `/api/publicidade` | POST | 5/min | 16 KiB streamed cap; Zod/placement/date/URL checks; server-side insert |

The route recheck found that the financial-audit POST handler initially trusted `Content-Length` alone before calling `request.json()`; chunked requests could omit that header. It now uses the shared `readBoundedJson` helper, which checks both declared and actual streamed bytes. The helper already has unit coverage in `tests/request-body.test.ts`.

The Super Admin routes repeat the role check inside the handler and use no-store responses for sensitive data. Public contact/advertising/ad endpoints do not require a user session; they are bounded by rate limits, input validation and server-side database access. No route uses client-supplied user IDs as trusted identity for ad telemetry.

## Vercel production environment metadata inventory — 07/12/2026

The Vercel project linked to this repository was identified as `moz-empresas`. Its project-specific environment listing returned 10 visible variables, all targeted to Production; `hiddenProductionEnvCount` was zero. The inventory was requested with decryption disabled. No environment-variable values, secret contents or encrypted payloads were read or copied into this repository.

Project-specific variable names observed:
- Public Supabase configuration: `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`.
- M-Pesa legacy hosting configuration: `MPESA_API_KEY` (Secret), `MPESA_PUBLIC_KEY`, `MPESA_API_BASE_URL`, `MPESA_MERCHANT_CODE`, `MPESA_SERVICE_PROVIDER_CODE`, `MPESA_ORIGIN`, `MPESA_C2B_PORT`, `MPESA_STATUS_PORT`.

This does not align with the current `.env.example` and `docs/MPESA-MANUAL-CONFIGURATION-AND-GAP-REVIEW.md`, which state that the M-Pesa gateway configuration is managed in the Super Admin interface, with API Key/Public Key in Supabase Vault, and that M-Pesa credentials/host/ports/Origin/shortcode must not be configured as hosting environment variables. The current branch M-Pesa client receives a runtime configuration object; the Sandbox Edge Function loads it through the service_role-only `get_mpesa_gateway_runtime_config` RPC. No direct Vercel environment read is present in those M-Pesa runtime paths.

The project-specific listing did not show `DATABASE_URL`, `DATABASE_SSL`, `TRUSTED_CLIENT_IP_HEADER`, `SUPABASE_SERVICE_ROLE_KEY`, `RESEND_API_KEY` or `RESEND_FROM_EMAIL`, although they are documented in `.env.example`. Shared/team-level or integration-provided variables were not enumerable through the available read-only listing operation, so this is not evidence that those values are absent from every Vercel runtime source. Their effective availability must be confirmed by the deployment owner without retrieving secret values.

No Vercel variables were added, changed or removed. The legacy M-Pesa hosting entries should be reconciled by the deployment owner after confirming that the current Vault-backed runtime is deployed and no rollback/older deployment depends on them. Removing `MPESA_API_KEY` or other Production variables without that confirmation is deliberately not part of this branch-only change.

### Supabase/Vercel M-Pesa configuration deployment gate

A read-only inspection of the connected Supabase project's `information_schema.columns` returned no table named `private.mpesa_gateway_config`. The Vault-backed manual configuration schema is therefore present in the repository migration history but is not yet present in that connected database. No Vault secret values or secret identifiers were read.

This confirms that the current branch's manual M-Pesa configuration UI/runtime is not yet validated against the connected Supabase project. The existing Production Vercel M-Pesa variables must not be removed until the owner has applied the approved migrations to a non-production Supabase environment, provisioned Vault credentials through the intended admin flow, deployed the matching Edge Function, and verified Sandbox initiation/status reconciliation. This remains an explicit release gate; no Supabase or Vercel configuration was changed.
