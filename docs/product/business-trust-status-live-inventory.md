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
