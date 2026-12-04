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
