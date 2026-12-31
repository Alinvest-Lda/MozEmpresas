# Business trust statuses and tender dossier service

**Status:** product contract for implementation; no production schema or payment changes authorised by this document.
**Scope:** special back-office business tags, public trust indicators, paid verification/certification, per-tender dossier preparation, corporate recommendations and a shareable business capability profile.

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


## 13. Corporate recommendation letters (certified benefit)

An active `certified` business may request corporate recommendation/abonatory letters from:
- an existing MozEmpresas business/user that confirms it was a client; or
- a company not yet on MozEmpresas, invited by the certified business to join and respond to the request.

The request is initiated by the certified business and identifies the intended recommending company/contact, the business relationship being declared and a proposed text or structured facts. The platform must not assert that a client relationship exists merely because an invitation was sent.

### First-request approval

For the first recommendation request between the same recommending business and the certified business:
1. The recommending party receives a secure request/invitation and authenticates or creates its account.
2. It confirms whether it recognises the business relationship and may decline without publishing anything.
3. If it accepts, it either edits and approves the final letter text, or uploads its own final document.
4. Where the text is approved in the platform, the generated document may use the recommender's corporate identity elements that the recommender controls or has supplied (legal/display name, logo and corporate contacts/letterhead). The recommender must explicitly approve the exact final version before release.
5. The platform records the approver, organisation, version, approval timestamp and immutable document fingerprint.

The system must never apply a corporate identity, signature, stamp, seal or approval on behalf of a company without that company's explicit authorisation. An uploaded document remains the recommender's own document; the platform does not rewrite it or imply that it has independently verified its claims.

### Subsequent collection

After the first approved/uploaded recommendation exists for that same recommender–beneficiary business relationship, later requests from the certified business are collection requests only:
- retrieve or issue another copy of the already-approved document/version;
- do not restart drafting, ask for a new approval, or silently alter its text;
- do not create a new recommendation or imply a fresh endorsement;
- record each collection, recipient/purpose where supplied, actor and timestamp.

A new approval cycle is required only if the recommender explicitly replaces/revokes the reference or the certified business requests a materially different statement and the recommender agrees to create a new version. Revocation must prevent future collection and sharing while preserving the audit record and copies already lawfully delivered.

### Security and integrity

- Only an active certified business may initiate these requests.
- A recommender can approve/upload only for its own organisation and through an authorised corporate representative.
- Existing-user requests must be addressed to a verified organisation relationship/contact, not an arbitrary account selected by email alone.
- Invites to non-users must be single-use or securely expiring, bound to the intended organisation/request, and must not expose the proposed letter publicly.
- A requestor cannot approve on behalf of the recommender, edit an approved version, or download a draft as an approved letter.
- Private documents remain private; access is limited to the parties and authorised reviewers where required. Every view, download, approval, upload, revocation and collection is auditable.
- The platform must distinguish a recommendation supplied by a third party from a MozEmpresas verification/certification decision. It is not a guarantee of performance or tender award.

Suggested lifecycle:
`DRAFT → INVITED/PENDING_RESPONSE → RELATIONSHIP_CONFIRMED → APPROVED_OR_UPLOADED → AVAILABLE_FOR_COLLECTION`
with `DECLINED`, `EXPIRED`, `REVOKED` and `SUPERSEDED` as appropriate. The first approval is the gate; repeat collection does not re-open that gate.

## 14. Shareable business capability profile (additional certified benefit)

An active `certified` business receives a shareable **Perfil de Capacidade Empresarial**: a controlled public/private presentation page and exportable document that can be sent to prospective clients, suppliers and contracting entities.

The profile may assemble:
- approved business identity, sector, location and public contacts;
- active public trust indicators (`verified` and `certified`, plus other permitted public tags);
- market certifications and scopes that have passed evidence review, with status and dates where disclosure is authorised;
- products/services and capability statements maintained by the business;
- recommendation letters that their issuing businesses have explicitly approved for sharing;
- a clear last-updated timestamp and a link back to the MozEmpresas business profile.

Controls:
- the certified business chooses which optional sections and recommendation letters are shared and can revoke a share link;
- only active, approved information is included; drafts, private evidence, reviewer notes, internal IDs, and the `owner` tag are never exposed;
- each shared profile/document is generated from a versioned snapshot, with an audit record of creation, update, access and revocation;
- the profile must clearly distinguish MozEmpresas-validated status/evidence from company-supplied claims and third-party recommendations;
- no automatic claim of legal compliance, tender eligibility, technical qualification or guaranteed award is made;
- access to the profile does not grant access to source evidence or private recommendation files.

This is a presentation and supplier-readiness benefit, not a tender discovery or bidding module. It reuses the public business profile and approved trust/reference data rather than creating a second directory.

## 15. Acceptance gates for recommendations and capability profiles

Tests must prove:
- only an active certified business can create a recommendation request;
- a recommender must authenticate/accept and explicitly confirm the relationship;
- only an authorised representative of the recommending organisation can approve the exact final text or upload the final document;
- the requester cannot approve or modify a recommender's document;
- repeat requests after the first approval only collect the same approved version and do not trigger a second approval;
- revoked/superseded recommendations cannot be newly collected or shared;
- external invitations are bound, expiring and single-use;
- private recommendation documents and drafts never appear in public endpoints;
- capability profiles include only selected, approved fields and explicitly shared references;
- revoking a share link blocks future access without deleting audit history;
- `owner`, private evidence and internal review data never appear in profile exports or public responses.


## 16. Technical foundation delivered in PR #27

The first backend foundation is represented by migration
`20261231110000_certified_recommendations_profile.sql`:

- Private recommendation records bind the beneficiary and recommender businesses; external invitations are bound to the invited email and a hashed, expiring token.
- The invited business must authenticate, prove control of its organisation and accept the invitation before it can approve or upload.
- Only an authorised owner/admin of the recommending business may approve the final text, upload the final PDF or decline. The beneficiary cannot approve its own recommendation.
- Approval is versioned. The unique business-pair constraint prevents creating a second request for an already-known recommender; the beneficiary uses the collection RPC to obtain the same approved version again.
- The dedicated private `business-recommendations` bucket allows upload only by the recommending organisation while pending; both parties can read after approval. Client-side update/delete is denied.
- Recommendation and collection events are retained in an audit table.
- Capability-profile snapshots are restricted to an explicit top-level field allowlist, reject the `owner` key, require an active `certified` tag and public/non-archived business state for link access, and use hashed bearer tokens with revocation/optional expiry.
- Profile-share creation, access and revocation are audited.

The migration and isolated PostgreSQL setup/verification scripts are added, and CI now contains a dedicated E2E job for approval, repeat collection, external invitation acceptance, private document access, share access, owner exclusion and revocation.

**Delivered since this foundation:** dashboard forms for requesting and reviewing recommendations, invitation acceptance, text approval or private PDF upload, collection, revocation and share-link management; a print-ready corporate-letter view for approved text; secure token hashing/generation; database-built capability-profile snapshots; a public token-protected profile page; and an authenticated invitation-acceptance page. Repeated requests to the same business reuse the original approval and collect only; no second approval workflow is created. Public profile reads refresh trust tags and recommendations so issuer revocation takes effect on existing links. Uploaded PDFs remain private and are not embedded in public snapshots. Business managers can read their own trust tags without exposing `owner` publicly. Storage access is checked through narrowly scoped SECURITY DEFINER helpers to avoid policy recursion and enforce recommender/beneficiary boundaries.

**Fechado em 31/12/2026:** ver a secção 17.

## 17. Fecho funcional (31/12/2026)

As migrations `20261228123000`, `20261231100000` e `20261231110000` e as interfaces correspondentes completam o fluxo. Não foram aplicadas a produção.

**Empresa** (`/dashboard/confianca`): pede a verificação, a certificação ou um dossier por concurso; paga com créditos ou pagamento directo; envia ou reutiliza documentos privados; acompanha as decisões, a validade e a renovação; descarrega o dossier entregue. Em `/dashboard/confianca/recomendacoes` pede, responde, recolhe e revoga cartas, e cria ligações do Perfil de Capacidade escolhendo o que mostrar.

**Back office** (`/dashboard/admin/confianca`, permissão `trust.review`): fila, resumo por tipo com receita, documentos com registo de abertura, lista de documentos por pedido, decisões justificadas e histórico. Ninguém decide pedidos de uma empresa que representa. As definições exigem `commercial.manage`.

**Regras garantidas na base de dados**
- `verified` e `certified` só ficam activas com um pedido pago e aprovado; o Super Admin pode suspender ou revogar, mas não conceder sem esse pedido. `partner`, `sponsor` e `owner` são atribuídas pelo Super Admin.
- A certificação exige um certificado de mercado com emissor, referência, âmbito e datas, e nunca dura mais do que ele.
- O dossier exige `verified` ou `certified` activa no pedido e no pagamento.
- Um serviço associado a um destes pedidos não pode ser comprado fora dele. Repetir o pagamento não cobra duas vezes; uma devolução cancela o pedido.
- Os serviços marcados como configuração não têm custo para `partner`, `sponsor` e `owner`: a cobrança é recusada e o pedido segue directamente para atribuição.
- Uma classificação expirada deixa imediatamente de contar no perfil, nos dossiers, nas cartas e nas ligações já enviadas.

**Decisões que pertencem à ALINVEST** (até lá, cada pedido aparece como indisponível): serviço e preço de cada tipo, documentos exigidos, validade em dias e serviços que são de configuração. Tudo se define em `/dashboard/admin/confianca/definicoes`, sem alterar código. O prazo de conservação dos documentos e a política de devolução após recusa continuam por definir.
