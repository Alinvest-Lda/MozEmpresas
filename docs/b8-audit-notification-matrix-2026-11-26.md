# B8 — Cross-module audit and notification ownership matrix (implementation inventory)

Updated 26/11/2026. This is a source inventory, not a claim that every event has been verified end-to-end. Notification delivery is currently in-app; no delivery SLA or durable external retry service is assumed.

| Domain | Mutations | Audit source | User-facing notification ownership | Admin visibility |
|---|---|---|---|
| Accounts/staff | account state, staff access | account/staff governance audit | users/access surfaces |
| Business directory governance | ownership transfer, visibility, archive/restore | business_admin_audit_log (F3.56, reasoned immutable history) | Implemented in migration `20261204150000_b8_t04_business_governance_owner_notifications.sql` (pending application and delivery verification): transfer notifies previous and new owner; visibility/archive/restore notify current owner; administrative reasons are not disclosed | Admin company governance page |
| Account/profile state | account activation, suspension, deletion request | account_admin_audit_log (F3.49) | account governance notification wiring (F3.40) | account/staff governance surfaces |
| Listings | moderation state | listing_moderation_events (F3.57/F3.62), immutable actor/before/after and mandatory 8–500 character reason via admin_set_listing_status | listing owner notification trigger (F3.58); reason is disclosed only where explicitly designed | offers moderation history |
| Opportunities | moderation; application submit/status | opportunity/application event triggers | opportunity moderation; owner history |
| Partner ads | campaign lifecycle | partner campaign status events | partner advertising history |
| Business ads | request/promotion status | advertising_admin_events | advertising history |
| Platform Services requests | status/quote | service_request_admin_events + status events | services admin |
| Service orders/payments | checkout, settlement, adjustments | order/payment audit and reconciliation | service reconciliation |
| Support | creation, assignment, status, priority, replies | support_ticket_events (F3.37/F3.61), actor/before/after and mandatory reason for Super Admin assignment/status changes | one canonical recipient-aware trigger (F3.38); F3.64 removes private message excerpts; support notifications only announce activity and link to the authenticated ticket | support queue and event timeline |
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


## 04/12/2026 — B8-T07/T08 evidence reconciliation

### Support first-response ageing
The Super Admin queue calculates factual first-response ageing from ticket creation to the first `BACKOFFICE` message, and actual response duration once answered. No target hours, remaining/overdue time or SLA breach indicator is configured. No response target has been approved; do not imply an internal or customer-facing response commitment. Metrics are derived from existing ticket/message records without duplicate mutable timer state.

### Support priority and SLA
Priority changes now use the Super Admin-only `admin_set_support_ticket_priority` RPC, with a mandatory reason and row lock. The existing `support_ticket_events` trigger captures actor and before/after priority in the same transaction. The queue calculates factual first-response ageing from the first BACKOFFICE message; no response target or SLA breach is configured until a service-level policy is approved.

### Support notification privacy and ownership
The canonical support notification trigger is `notify_support_message_recipient_trigger`, installed by F3.38. F3.38 explicitly removes the duplicate F3.73 trigger/function. F3.64 replaces the canonical recipient function so notifications contain no private message excerpts; only a subject-level activity notice and a link to the authenticated ticket are emitted. Delivery is in-app and transaction-coupled to message insertion. There is no durable external delivery queue, provider retry worker, delivery attempt ledger or administrator retry surface.

### Cross-module audit writer inventory (source-level)
- Account lifecycle: `account_admin_audit_log` (F3.49) and reasoned Super Admin lifecycle RPCs; account notification ownership consolidated in F3.40/F3.41.
- Business ownership/visibility/archive: `business_admin_audit_log` (F3.56); owner notifications implemented by B8-T04 migration, pending application to the target database.
- Listings: `listing_moderation_events` (F3.57/F3.62), with mandatory reason and immutable actor/before/after values; moderation notifications owned by F3.58/F3.70.
- Opportunity applications: `opportunity_application_events` (F3.37) with actor and before/after status; status notification emitted by the same event trigger.
- Support: `support_ticket_events` (F3.37/F3.61), including actor, before/after values and mandatory reason for privileged assignment/status mutations.
- Service requests: `service_request_admin_events` and status history (F3.72/B8-T05), including reasoned Super Admin quote and assignment mutations; status notification remains owned by the transactional status event path.
- Advertising and partner campaigns: dedicated campaign/payment/settlement event tables and reasoned moderation RPCs (F3.66–F3.99/F4.12–F4.14); lifecycle notifications are module-owned.
- Partner institution: dedicated partner operational histories and contract/engagement audit events; source-by-source recipient mapping remains to be completed.
- Financial service orders/payments: order, payment and reconciliation event records; settlement and refund history must remain authoritative and not be replaced by notification records.

### Notification inbox access and resource links
The notification inbox reads at most 100 rows with an explicit `user_id = auth.uid()` filter. Single-item and bulk read actions also constrain updates to the authenticated recipient and unread rows. Resource slugs/IDs are resolved through the recipient's normal Supabase client and therefore remain subject to each resource table's RLS; missing or inaccessible resources do not gain a privileged lookup path. Support links are role-routed to the user's own support area or the Super Admin queue. Partner service execution links are shown only to active Super Admins; partner campaign links route active partner-account users to `/parceiro/publicidade` and Super Admins to the administrative campaign review. Business promotion notifications route to the authenticated business advertising workspace. The inbox does not expose a global recipient list or aggregate notification bodies.

### Event-to-recipient-to-resource matrix (reviewed 04/12/2026)

| Event family | Intended recipient(s) | Resource reference | Authenticated destination |
|---|---|---|---|
| Account governance | Affected account user | Account lifecycle | `/dashboard/conta` |
| Business ownership/visibility/archive | Relevant business owner(s) | `BUSINESS` | Resolved business slug at `/empresas/[slug]` |
| Listing moderation | Listing owner | `LISTING` | `/marketplace/[id]` |
| Opportunity application status | Applicant | `OPPORTUNITY_APPLICATION` | Parent opportunity at `/oportunidades/[slug]` |
| Saved-search match | Saved-search owner | `BUSINESS`, `LISTING`, or `OPPORTUNITY` | Resolved resource page |
| Support conversation | Ticket owner; assigned active Super Admin or active Super Admin queue | `SUPPORT_TICKET` | User support area or Super Admin support queue |
| Platform service request | Requester | `SERVICE_REQUEST` | `/dashboard/servicos` |
| Commerce order | Authenticated order participant | `ORDER` | `/dashboard/marketplace?tab=negociacoes` |
| Business advertising/payment | Business owner and eligible business members | `BUSINESS_PROMOTION` | `/dashboard/publicidade` |
| Partner advertising/payment | Active partner-account members | `PARTNER_AD_CAMPAIGN` | `/parceiro/publicidade`; Super Admin review at `/dashboard/admin/parceiros/gestao#campanhas` |
| Partner backoffice assignment/status | Assigned active platform staff | `PARTNER_SERVICE_ENGAGEMENT` or `PARTNER_AD_CAMPAIGN` | Super Admin partner operations workspace |

The inbox now also routes account and payment notification types to the authenticated account/finance areas. Resource lookup uses the recipient's normal Supabase client and remains subject to table RLS. A missing or inaccessible resource does not trigger a service-role fallback. This matrix covers the currently identified notification families; newly introduced resource types must add an explicit recipient and route mapping before release.

### Durable notification failure review (B8-T07/T08)
The `notification_delivery_failures` ledger records best-effort in-app notification insert failures for the F404 partner M-Pesa failure path, F413 business M-Pesa confirmation path and F414 business/partner campaign status paths. It stores only module/function, resource type/ID, SQLSTATE and timestamp; no recipient identifier, notification body, payment data or raw exception text. The write helper catches its own failures and emits a warning, so telemetry cannot reverse the underlying payment/status mutation. The Super Admin review page is protected by a server-side gate and RLS; review acknowledgement requires a reason and records reviewer/time. This is operational review, not a generic retry queue.
Support message notifications remain part of the support-message transaction and are recipient-scoped; a failed insert prevents the message transaction from committing, allowing the caller to see and retry the message operation. No email, SMS or push delivery provider is currently represented by this ledger.

### Remaining B8-T08 gaps
There is no single canonical cross-module audit writer, nor a complete event-to-recipient catalogue for every finance, partner and admin action. This is intentional module-level transactional history, not a central generic audit table. Remaining work is to complete the source-to-event and event-to-recipient inventory, verify notification read/link authorization for each resource type, add safe idempotency where a source can be retried, and provide observable failure/retry handling where delivery is asynchronous. Do not introduce a second notification trigger or expose private message bodies, internal reasons, recipient identifiers or finance details in aggregate views.
