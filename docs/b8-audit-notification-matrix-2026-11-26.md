# B8 — Cross-module audit and notification ownership matrix (implementation inventory)

Updated 26/11/2026. This is a source inventory, not a claim that every event has been verified end-to-end. Notification delivery is currently in-app; no delivery SLA or durable external retry service is assumed.

| Domain | Mutations | Audit source | User-facing notification ownership | Admin visibility |
|---|---|---|---|
| Accounts/staff | account state, staff access | account/staff governance audit | users/access surfaces |
| Business directory governance | ownership transfer, visibility, archive/restore | business_admin_audit_log (F3.56, reasoned immutable history) | Implemented in migration `20261204150000_b8_t04_business_governance_owner_notifications.sql` (pending application and delivery verification): transfer notifies previous and new owner; visibility/archive/restore notify current owner; administrative reasons are not disclosed | Admin company governance page |
| Account/profile state | account activation, suspension, deletion request | account_admin_audit_log (F3.49) | account governance notification wiring (F3.40) | account/staff governance surfaces |
| Listings | moderation state | listing lifecycle notification trigger (F3.57/F3.62) | listing owner notification trigger (F3.58), with moderation reason where available | offers moderation |
| Opportunities | moderation; application submit/status | opportunity/application event triggers | opportunity moderation; owner history |
| Partner ads | campaign lifecycle | partner campaign status events | partner advertising history |
| Business ads | request/promotion status | advertising_admin_events | advertising history |
| Platform Services requests | status/quote | service_request_admin_events + status events | services admin |
| Service orders/payments | checkout, settlement, adjustments | order/payment audit and reconciliation | service reconciliation |
| Support | assignment, status, replies | support_ticket_events | support queue |
| Partner institution | contracts, engagements, documents, reports, entitlements | partner operational immutable history | institutional partner backoffice |
| Notifications | mark-read actions | recipient-scoped notifications | aggregate admin notifications metrics |

## Governance rules
- Each domain owns its transactional state event; avoid a second trigger that emits the same recipient notification.
- In-app notification rows are recipient-scoped and must never be joined into an aggregate admin display that exposes recipient identifiers or message bodies.
- Support message notifications contain no excerpts of private ticket bodies.
- Moderation reasons may be disclosed only to the affected owner where the source action is reasoned; do not expose internal notes or unrelated private data.
- A failed source query must not be rendered as an empty queue, zero count, or complete audit history.
- Payment and campaign activation must depend on verified settlement, not a provider request acknowledgement.
- This matrix requires implementation review and eventual validation. It does not certify delivery, retries, RLS, or complete event coverage.


## 04/12/2026 reconciliation

Business governance has immutable administrative audit and reason-required Super Admin RPCs, but the F3.56 migration does not emit an affected-owner notification. Do not add notifications until recipient semantics are explicit: ownership transfer should distinguish previous and new owner; visibility/archive/restore should notify the current owner. Keep internal reasons private unless product policy explicitly authorizes disclosure. Attachment cleanup remains best-effort; durable recovery is an open implementation item. This matrix remains an inventory, not delivery verification.


## 04/12/2026 — business governance owner notifications (B8-T04)

Migration `20261204150000_b8_t04_business_governance_owner_notifications.sql` adds an after-insert trigger on the existing immutable F3.56 audit log. Ownership transfers notify both the former and new owner; visibility/archive/restore notify the current owner. Notifications are recipient-scoped in-app records and intentionally omit the internal administrative reason. The insert is transactionally coupled to the governance audit event. Apply and verify the migration before treating delivery as operationally closed; no migration has been applied in this implementation tranche.
