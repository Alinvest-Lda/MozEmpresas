# Inventory of existing capabilities for trust statuses and tender dossiers

**Read-only production inspection:** Supabase project `zikjvjzbbfzrelbkaaci`, 2026-12-28.
**Repository inspection:** `main` at the time of review. This is an inventory, not a declaration that every flow is fully validated.

## 1. Confirmed reusable structures

| Capability | Existing object | Observed shape / relevance |
|---|---|---|
| Business identity | `public.businesses` | Has owner, name, slug, sector `category_id`, public flag and archive timestamp. No special business tag/status field was present in the inspected columns. |
| Economic sectors | `public.business_categories` | Separate sector taxonomy referenced by `businesses.category_id`; do not place special trust tags here. |
| Service catalogue | `public.platform_services` | Has slug, name, category, price, currency, billing, active and term/renewal fields. |
| Service orders | `public.platform_service_orders` | Has business/service linkage, amount, payment method, credits charged, status and idempotency keys. |
| Service subscriptions | `public.platform_service_subscriptions` | Existing service entitlement/term structure. |
| Credits | `public.business_credit_wallets`, `public.credit_transactions` | Existing business wallet and credit ledger; dossier orders should reuse rather than create another wallet. |
| Direct payments | `public.financial_payments`, `public.financial_documents` | Existing financial payment and document records with business linkage, method/status, proof, confirmation and reconciliation fields. |
| Service requests | `public.service_requests`, `public.service_request_status_events`, `public.service_request_admin_events`, `public.service_request_deliveries` | Existing operational request, state history, administrative events and delivery records. |
| Business/admin audit | `public.business_admin_audit_log`, `public.audit_logs` | Existing audit structures. |
| Private document storage | `partner-documents` bucket | Exists, private, 10 MiB limit; accepts PDF, DOCX, XLSX and common images. Currently named for institutional Partner records, so do not automatically mix business legal evidence into it without a scoped access review. |
| Payment proofs | `payment-proofs`, `partner-payment-proofs` | Both private; payment evidence buckets, not a replacement for a dedicated legal/certification evidence policy. |

All inspected public business and service tables had RLS enabled in the schema inventory. This does not, by itself, prove their policies are correct.

## 2. Existing catalogue item: verification

The active service catalogue contains:
- slug: `verificacao-empresarial`
- name: `Verificação empresarial`
- category: `Reputação e confiança`
- current configured price: 6,000 MZN
- billing: `ONE_TIME`
- default term: 7 days
- active: true

This is a real existing catalogue item, not a proposed price. Its current label and configuration are a candidate to map to the new `verified` status, but the inspection did not establish that it already collects legal evidence, has a review workflow, or grants a durable public trust tag. Do not assume the full new process exists.

Other active reputation services include Business Trust profile, due diligence, reputational monitoring and reports. They are distinct services and should not be conflated with verified/certified status.

## 3. Existing service purchase path

Repository code `lib/services/checkout-actions.ts` contains `purchasePlatformService`:
- validates signed-in user and business management permission;
- loads active `platform_services` record and rejects missing/zero/unpriced services;
- purchases using credits through `purchase_platform_service_with_credits`;
- supports M-Pesa through `create_mpesa_platform_service_order`, followed by financial payment initiation/reconciliation;
- carries idempotency keys for the purchase paths.

This is a suitable candidate for paid verification/certification and dossier order initiation, but must be extended carefully. It currently requires a positive catalogue price, so zero-charge exemptions must not be implemented by simply inserting a zero-priced paid order. A separate server-authorised free-configuration path or a well-defined entitlement check is needed.

The code `lib/services/actions.ts` separately handles operational service requests and admin transitions. Keep this request/delivery workflow where it remains useful; do not confuse it with paid catalogue checkout.

## 4. Confirmed gaps from the inspected schema

No table names matching business verification, certification, trust status, tender dossier or tender were found in the inspected `public` and `private` schemas, apart from existing financial documents and Partner documents.

No dedicated lifecycle records for:
- business legal-document verification;
- market certification review;
- verified/certified status grant/revocation/expiry;
- one-tender-per-order dossier requests;
- dossier preparation/delivery.

These are schema gaps based on the inspected live catalogue, not proof that no partial UI or unindexed code exists.

## 5. Implementation implications

1. Add a dedicated special-tag/status model independent of `business_categories`; keep status history and back-office decisions.
2. Map the existing `verificacao-empresarial` service to the `verified` workflow after code-level inspection and migration design. Preserve its current price as the existing configured value unless the product owner changes it; do not silently change catalogue pricing.
3. Add a distinct configurable `certified` catalogue item only after its fee and service configuration are approved. No price is invented in this implementation.
4. Add a dossier catalogue item/fulfilment type with per-tender request identity and independent payment order; price remains configurable.
5. Extend `purchasePlatformService` or its transactional RPC layer to enforce eligibility and special-tag exemptions server-side. Preserve credit and direct-payment reconciliation semantics.
6. Do not use `partner-documents` for company evidence without checking bucket policies and existing Partner-only authorization. Prefer a dedicated private evidence bucket or explicitly scoped storage paths/policies.
7. Public directory/profile/search queries must use an explicit public projection. Publicly expose only active `partner`, `sponsor`, `verified`, `certified`; never select/serialize `owner`.
8. Test every public surface and search/indexing path for `owner` leakage; static UI hiding is insufficient.
9. Preserve existing institutional Partner contract, campaign, payment and reconciliation tables. The new free-configuration rule applies to the business special tag and does not waive institutional commercial agreements.

## 6. What remains to inspect before implementation

- Exact RLS policies and storage object policies for all relevant buckets.
- Full definition and call sites of `purchase_platform_service_with_credits`, `create_mpesa_platform_service_order`, and direct payment confirmation.
- Public business directory and search query projections, server components and metadata generation.
- Admin permissions and audit helpers available for new review queues.
- Whether the current verification service has an existing front-end description or manual workflow that can be reused.

No DDL, RLS, storage policy, payment, production data or deployment was changed during this inspection.


## 7. Payment RPC and storage-policy inspection

The live definitions of `purchase_platform_service_with_credits` and `create_mpesa_platform_service_order` were inspected:

- Both require an authenticated caller whose `p_user_id` matches `auth.uid()`.
- Both validate business ownership or an `owner/admin/operator` business membership.
- Both require a positive configured service price; the credit RPC also rejects missing wallet/insufficient balance and atomically debits credits, inserts a service order, ledger consumption and paid financial document.
- The M-Pesa RPC creates a pending service order and pending financial payment, with business/idempotency locking. A retry returns the existing order/payment rather than initiating a duplicate.
- The existing cancellation RPC checks exact payment/order business, amount, currency and method linkage and records refund/cancellation adjustments.

**Consequence:** free service-configuration exemptions cannot be achieved by setting catalogue price to zero or bypassing the client checkout only. The purchase RPCs themselves reject zero-price orders and are intentionally transactional. Implement a separate audited free-configuration entitlement/request path, or extend the existing service-request flow with an explicit free classification; do not weaken paid checkout or fabricate a zero-value financial transaction.

The existing public business RLS policy permits public reads for non-archived businesses where `is_public=true`. A new public trust projection must therefore explicitly exclude `owner` and private evidence. RLS on `businesses` alone cannot safely protect a tag if the tag table is made publicly selectable without a separate projection/policy.

Storage policy observations:
- `partner-documents` is private, but its read/upload policies are scoped to internal Partner permissions (`partners.view`, `partners.manage`) or Super Admin. It is not a general business evidence bucket.
- `payment-proofs` is private and scoped to the uploading user's folder, with orphan-only deletion. It is intended for payment proofs, not legal/company evidence.
- No Storage object policies were returned for the `partner-payment-proofs` bucket in the inspected policy set; do not infer that it is suitable for company evidence.
- A dedicated private evidence bucket with owner/business membership upload rules and narrowly authorised reviewer access is the safer design candidate. Its exact policies need isolated tests before any migration is proposed.

The inspected `financial_payments` policies allow a business owner or authorised business members to read the business's payments; internal commercial permission controls back-office management. New verification/dossier payments should continue to use the existing payment and reconciliation records rather than a new table of ad-hoc payment state.

## 8. Remaining repository inspection

The server action for service purchase is confirmed at `lib/services/checkout-actions.ts`; the operational request action is `lib/services/actions.ts`. A complete call-site audit of public business pages/search and the admin permission map is still required before implementing a public tag projection or adding review actions. Do not claim `owner` leakage has been ruled out until all public projections, metadata, search results and server payloads have been checked.


## 9. Public directory and profile code paths inspected

The public directory and business profile are implemented in:
- `app/empresas/page.tsx`
- `app/empresas/[slug]/page.tsx`

The directory currently queries `businesses` with an explicit field list and filters `is_public=true`, `archived_at IS NULL`, sector and location. The profile page also uses explicit field lists for business data and metadata. Neither page currently queries a special-tag table, because no such table was found in the inspected schema.

The directory list query was also returning `owner_id`, although the page did not use it for rendering. This PR removes that unnecessary personal identifier from the public listing query/type as a narrow privacy improvement. It does not change the existing public RLS policy or the business owner relationship used internally.

The profile page's current trust area shows listing count, portfolio count and review rating; it does not yet display verification badges. When the new tag model is implemented, both directory cards and profile pages must load only the four public-display tags. The back-office-only `owner` tag must not be selected into either public payload.

Admin business management is currently at `app/dashboard/admin/empresas/page.tsx`, with governance actions in `lib/admin/business-governance-actions.ts`. The existing admin list has filters for name/visibility/archive state, not special tags. A new tag filter and review queue should use the existing Super Admin context and explicit platform permission model, with every grant/revoke/review action audited.

No change to the public trust indicator was made yet: without the status table, RLS/storage contract and review workflow, rendering or granting such a badge would be unsafe.


## 10. Branch implementation: special-tag foundation (not deployed)

Migration `20261228123000_business_special_tags_foundation.sql` has now been added to PR branch `feat/business-trust-status-tender-dossiers` (commit `87085d2f9480060bc589c1839133dbc54692bf87`). It has **not** been applied to Supabase or production.

The migration introduces:
- `business_special_tags`, with the five controlled keys, one row per business/key, active/suspended/revoked status and actor/reason/timestamps;
- `business_special_tag_events`, recording each grant/status change with actor, previous/new status, reason and timestamp;
- indexes for tag/status filtering and per-business history;
- a Super Admin-only `admin_set_business_special_tag` RPC that fails closed, validates the business/tag/status/reason and writes the history event transactionally;
- RLS that permits public reads only for active `partner`, `sponsor`, `verified` and `certified` tags on public, non-archived businesses; `owner` is excluded by the database predicate;
- direct client writes are revoked; changes must use the audited RPC.

This is a schema foundation, not the completed feature. No back-office filters/UI, public badges, evidence storage/review, payment gating, service-configuration exemption, dossier workflow or automated security tests have been implemented yet. Migration syntax and runtime RLS behaviour still require CI/local database validation and isolated negative tests before any production application.


## 11. Back-office and public presentation implementation (branch only)

The current branch now also contains:
- Super Admin business-directory filter by any of the five special tags (including internal `owner`), independent of the economic-sector filter.
- Per-business Super Admin forms to set a tag to active, suspended or revoked, with mandatory reason; the server action validates input and calls only `admin_set_business_special_tag`.
- A back-office event-history table showing the latest 100 special-tag changes, including business ID, actor, old/new status, reason and timestamp.
- Public directory cards and public business profiles display active `partner`, `sponsor`, `verified` and `certified` badges. Public queries explicitly whitelist those four keys; `owner` is not selected, rendered, indexed or used as a public filter.
- The administrative filter reports a query failure rather than silently presenting an empty result.
- The mutation RPC now serializes concurrent changes for the same business/tag pair with a transaction-scoped advisory lock before reading or writing the tag row.

These changes remain unmerged and undeployed. They depend on the new migration being applied in a controlled environment before runtime validation. No evidence storage, document-review lifecycle, paid verification/certification gating or free service-configuration exemption is implemented yet.

> **Actualização de 31/12/2026:** os pontos em falta acima foram implementados. Ver a secção 17 de `business-trust-status-and-tender-dossiers.md`.
