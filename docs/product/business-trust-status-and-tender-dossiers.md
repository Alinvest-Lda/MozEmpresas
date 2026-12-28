# Business trust statuses and tender dossier service

**Status:** product contract for implementation; no production schema or payment changes authorised by this document.
**Scope:** special back-office business tags, public trust indicators, paid verification/certification and per-tender dossier preparation.

## 1. Business classification

Special tags are a back-office classification independent of the economic-sector taxonomy in `business_categories`. They are filters/attributes attached to a business and must not replace or mutate its sector.

Initial controlled values:
- `partner`
- `sponsor`
- `owner`
- `verified`
- `certified`

A business may have more than one tag where the back office explicitly grants compatible statuses. The implementation must define uniqueness per business/tag and preserve status history (grant, suspension, revocation, expiry, actor, reason and timestamps). Tags are not user roles, account types, partner portal memberships or sector categories.

The internal `partner` business tag must not be confused with institutional `partner_accounts` records or resurrect the retired external Partner workspace.

## 2. Public visibility

When a business or its content is exposed publicly:
- `partner`, `sponsor`, `verified` and `certified` must produce a visible, accessible public indicator.
- `owner` is strictly internal and must never be serialized into public queries, page props, metadata, API responses, search indexes or public filters.
- Public indicators must be based on active status only. Pending, rejected, suspended, revoked or expired statuses are not displayed.
- Public surfaces should expose a safe label and status, never private evidence, internal notes or reviewer identity.

The back-office filtering interface can filter by all five tags, including `owner`.

## 3. Free service configuration exemptions

For businesses tagged `partner`, `sponsor` or `owner`, service configuration is always free of charge:
- no service configuration fee, paid activation or checkout;
- no credit debit or direct payment order for the exempt configuration;
- preserve operational request, review, delivery, audit and notification flows where they still serve a purpose;
- Partner operators work offline and must not be charged.

The exemption must be enforced server-side, not only hidden in the UI. A mixed-tag business remains exempt if any one of these three exemption tags is active. It does not exempt unrelated paid services or third-party transactions unless the service catalogue explicitly defines them as configuration charges.

For all other businesses, existing service pricing/payment rules remain unchanged.

## 4. Verified business status

`verified` is a paid status. The applicant submits the ordinary legal documents normally required to identify and validate a registered business. The back office reviews the evidence and decides approval/rejection.

Required lifecycle:
`NOT_REQUESTED → PAYMENT_PENDING → UNDER_REVIEW → VERIFIED`
with terminal/exception outcomes `REJECTED`, `CANCELLED`, `EXPIRED`, and `SUSPENDED` where operationally justified.

Rules:
- Do not activate the status from a payment request, uploaded receipt or pending transaction.
- Require confirmed payment and successful document review before granting the active tag.
- Store evidence privately with controlled access, file validation, retention policy and audited downloads.
- Capture reviewer, decision, reason, timestamps and evidence version.
- Do not invent fee amounts, document lists beyond the ordinary legal-document checklist approved by the business, or validity periods. These remain configurable back-office catalogue/policy values.

## 5. Certified business status

`certified` is a paid status with a stronger evidence threshold. It includes the ordinary legal-business documents required for verification and relevant market certifications (for example ISO certificates or equivalent recognised industry certifications).

Approval requires:
- legal-business documentation review;
- certification evidence review, including issuer, certificate identifier, scope, covered entity/site, issue/expiry dates and validity checks where applicable;
- explicit reviewer decision.

A certification claim must not be inferred from a company name, self-declared text or uploaded image alone. Do not imply MozEmpresas itself certifies the business or accredits training/certification providers.

The certified status must not silently waive the legal-document review. Whether it also grants the `verified` tag is a separate back-office decision; the data model should allow both tags, but must not auto-grant one from the other without an explicit approved policy.

Use the same payment and lifecycle safeguards as `verified`, with a distinct configurable fee and evidence checklist. Do not invent prices or validity periods.

## 6. Tender dossier organisation service

Businesses with an active `verified` OR `certified` status are eligible to request the dossier organisation service. This does not restore the removed Concursos module and does not create tender discovery, publication, bidding, candidate or procurement-award workflows.

Each request is for one specific tender/procurement opportunity and is separately chargeable:
- request identifies the tender, contracting entity, reference/deadline and the requested dossier scope;
- business selects payment using platform credits or an existing direct-payment channel;
- each dossier request has its own order, price snapshot, payment state, fulfilment state and audit history;
- do not reuse a payment across different tender dossiers;
- no work starts until payment is confirmed, unless a specifically authorised internal exception is recorded;
- credit debit must be atomic and idempotent; direct payments must be reconciled before fulfilment;
- duplicate submissions/retries must return the existing request/payment outcome rather than create duplicate charges.

Suggested request lifecycle:
`DRAFT → PAYMENT_PENDING → PAID → IN_PREPARATION → REVIEW → READY → DELIVERED`
with `CANCELLED`, `REJECTED`, `REFUND_PENDING`, `REFUNDED` where appropriate. Define transition permissions and refund rules before implementation.

The service organises the company's dossier for a named tender. It must not guarantee eligibility, compliance acceptance, tender award or success. The company remains responsible for the accuracy and completeness of its evidence.

## 7. Shared payment and financial controls

Reuse the existing catalogue, service-order, wallet/credit ledger, direct-payment, financial-payment, refund, notification and audit infrastructure wherever its semantics fit. Do not create a second wallet or parallel payment ledger.

For each paid status or dossier request:
- immutable price/currency snapshot at order creation;
- unique idempotency/reference key;
- atomic credit consumption or reconciled direct-payment confirmation;
- payment/order/business linkage validation;
- no activation/fulfilment from pending or unverified payment;
- refunds/voids use existing guarded financial workflows;
- actor, timestamps, decision and state transitions are auditable.

Do not charge Partner operators or create a payment obligation for exempt business service configuration. Existing institutional Partner advertising, contract, settlement and refund records remain separate and must not be deleted merely because Partner business configuration is free.

## 8. Back-office capabilities

Back office needs:
- search/filter by each special tag and combinations;
- grant/revoke/suspend status with permission checks and mandatory reason;
- verification and certification queues with evidence review;
- configurable fee and evidence checklist per status (no hard-coded price);
- status history and private evidence access audit;
- dossier request queue, payment reconciliation and fulfilment management;
- reports separating status revenue from dossier-service revenue.

Only authorised commercial/operations reviewers may decide status and fulfilment. High-impact financial decisions retain existing separation-of-duties and Super Admin controls.

## 9. Data protection and security

- Keep legal and certification evidence in private storage; never use public buckets or public URLs.
- Apply least-privilege access, server-side ownership checks, RLS and audited back-office access.
- Public directory queries return only safe public tags and approved display labels; explicitly omit `owner`.
- Prevent a business manager from granting its own verified/certified status or altering review/payment state.
- Validate MIME type, size, file ownership and upload lifecycle; clean up orphaned uploads safely.
- Protect all payment/order transitions against concurrency, replay and cross-business references.

## 10. Retirement and preservation

Remove obsolete flows only after confirming they have no remaining operational purpose. Do not reintroduce the retired Partner external workspace or the removed Concursos module. Preserve institutional Partner back-office management and historical contracts, campaigns, payments, documents, reconciliations and audit records. Preserve existing paid service and advertising flows for non-exempt businesses.

## 11. Implementation sequence and acceptance gates

1. Inventory current business schema, service catalogue/checkout, wallet, direct payment, document storage, admin queues, public directory/search and audit functions. Map existing tables/RPCs before proposing DDL.
2. Design a separate special-tag/status model and migration plan; do not write these values into sector categories.
3. Add server-side free-configuration exemptions and regression tests for partner/sponsor/owner versus ordinary businesses.
4. Implement private evidence submission and back-office review for verified/certified, with payment-confirmation gating.
5. Implement one-tender-per-request dossier ordering using existing payment infrastructure.
6. Add public safe badges and ensure owner is absent from every public response/index.
7. Add negative authorization, RLS, idempotency, concurrency, financial reconciliation, lifecycle and privacy tests.
8. Update product documentation and closure matrix with reproducible evidence.

Acceptance requires tests proving:
- sector category remains unchanged by special tags;
- each tag filters independently and can be combined;
- partner/sponsor/owner never pay service configuration fees through any server/API path;
- partner operators are not charged;
- owner never leaks to any public surface;
- public partner/sponsor/verified/certified indicators appear only for active statuses;
- verification/certification cannot activate before confirmed payment and review;
- certified requires legal and certification evidence;
- only verified/certified businesses can order a dossier;
- each dossier is separately paid and linked to exactly one business and tender;
- credit/direct payment retries cannot double charge or fulfil;
- historical institutional and financial records remain intact.

## 12. Explicitly unresolved configuration (do not guess)

- Fees for verified, certified and dossier preparation.
- Approved legal-document checklist and certification acceptance policy.
- Status validity/renewal periods and evidence retention periods.
- Dossier deliverable checklist, turnaround commitments and cancellation/refund policy.
- Which existing service catalogue items should represent verification, certification and dossier preparation.

These are back-office configuration/product-policy decisions; implementation must use configurable values and must not fabricate them.
