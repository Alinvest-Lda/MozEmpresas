# MozEmpresas — Bulk Closure Programme (canonical, 25 Nov 2026)

## Governing decisions
Canonical execution order. Work on `closure/m1-b8` for M1 implementation; do not merge to `main` or publish outside an explicitly approved milestone. Do not repeat closed interventions or increase closure percentage without evidence.

## Product/business baseline
- MozEmpresas is a Mozambican business discovery directory and digital marketplace for companies, products, services and opportunities.
- Public directory/profile surfaces expose only active and approved public data.
- Marketplace is business-interest/negotiation; buyer/seller payment and delivery remain outside MozEmpresas.
- Platform Services are platform service orders. Credit and M-Pesa paths must remain distinct and require authoritative settlement, idempotency, reconciliation and compensating refunds.
- Partner is a strategic account, separate from business/company profiles. Latest decision: one active user per Partner organization. No multi-manager UX or membership paths; replacement is sequential after documented revocation.
- Partner workspace covers opportunities, partner advertising by request, relationship operations, contracts/documents and factual activity indicators. Do not promise market intelligence without external sources and methodology.
- Super Admin is the platform control plane for moderation, account governance, partner accounts, opportunities, support, service requests, advertising, credits/finance, reconciliation, audit, notifications and system configuration.
- Contests remains removed. Opportunity flows remain required for Partner product.

## Bulk close sequence

### B0 — Repository and database source-of-truth
1. Reconcile migration ledger to SQL files by normalized names, versions and SQL content/hash; classify missing, renamed, duplicate-effect and safe obsolete artifacts. Do not delete/replay production migration history for cosmetic count alignment.
2. Inventory tables, views, policies, triggers, indexes, functions/RPCs, Edge Functions, environment references, Storage, routes, API handlers and actions.
3. Establish canonical ownership for repeated configuration: env names, payment routing, identity/tenant helpers, state machines, event/notification handlers, audit, design tokens and shells.
4. Remove duplicates only after call sites and dependencies prove safe. Where deletion is unsafe, mark deprecated and remove runtime references first.

### B1 — Security and access
Close the access matrix for anonymous, user, business, Partner single-user, platform staff and Super Admin. Review RLS, grants, RPC execute, SECURITY DEFINER/search_path, Storage and API routes. Remove redundant policies/helpers only after tracing dependencies. Reconcile Partner invite/claim/revoke/replacement and audit coverage.

### B2 — Public discovery and identity
Registration/login/confirmation/recovery/session/account status/deletion. Directory, profiles, categories, search/contact. Listing lifecycle, attachments and cleanup. Favorites, saved searches and alerts with filters, opt-out and deduplication. Trace legacy routes before removal.

### B3 — Marketplace
Listing lifecycle and moderation. Buyer interest, seller notification, participant access, allowed transitions, cancellation/completion and history. Keep off-platform payment/delivery clear. Consolidate state, audit and notification ownership.

### B4 — Platform Services
Canonical catalogue/pricing/eligibility. Request/order, quote/approval, execution, completion/cancellation, expiry/renewal. Separate credit and M-Pesa checkouts. Atomic settlement/audit/notifications/refunds/reconciliation. Reconcile service_requests vs platform_service_orders without dropping data.

### B5 — Credits and finance
Wallet/ledger invariants; purchase request/proof/admin decision; M-Pesa callback identity/idempotency/amount/currency/reference validation; audited adjustments and refunds; financial reports and admin UX.

### B6 — Advertising
Canonical product/pricing/slots/capacity/dates/targeting. Business ad request/payment/moderation/delivery/telemetry/billing. Partner ad request/review/payment document/activation only on settlement/pause/end/cancel/refund. Capacity locking, reference integrity, deduped events, sourced analytics. Remove obsolete catalogue paths only after replacement.

### B7 — Partner workspace
Single active user and sequential replacement. Opportunities lifecycle/candidates/status/history/notifications. Define partner services/entitlements/exclusivity terms, scope, validity, renewal, suspension and audit. Contract/document vault. Relationship accountability/performance/action plans. Activity indicators must be factual; intelligence needs real sources.

### B8 — Super Admin

#### B8 execution in bulk tasks (10 elements each)
Tasks are executed as cohesive batches; individual micro-interventions are not reported as separate progress. Do not close a task until all ten elements are implemented (not tested) and documented.

**B8-T01 — Financial and monetisation control plane (10/10 elements):**
1. Plans/subscriptions query integrity; 2. business-ad product catalogue; 3. partner-ad catalogue; 4. campaign/promotions visibility; 5. impression/click metrics; 6. financial overview RPC failure states; 7. cross-module reconciliation RPC failure states; 8. integrity audit F3.28 failure/sample states; 9. resolution queue F3.29 action/history states; 10. M-Pesa sandbox safety, single-attempt handling and distinction between gateway acceptance and settlement.
- **Task implementation status: 10/10 elements addressed in the Admin financial control surface (implementation-only; not runtime-verified).**
  1. Plans/subscriptions: query error states and active-plan count not fabricated on failure.
  2. Business-ad catalogue: query errors handled and catalogue distinguishes unavailable from empty.
  3. Partner-ad catalogue: same error/empty separation.
  4. Promotions: list-query error state handled.
  5. Delivery telemetry: impressions/click query failures tracked.
  6. Financial overview: RPC error state; missing optional fields display unknown instead of zero.
  7. F3.27 reconciliation: dedicated error/availability state.
  8. F3.28 audit: error state, sample limit, issue severity/detail rendering.
  9. F3.29 queue: status, assignment, notes, evidence, history; strict API payload types/trim/limits; RESOLVED requires note+evidence and IGNORED requires reason; successful action refreshes history and server-rendered state.
  10. M-Pesa sandbox: explicit sandbox/test recipient/amount/shortcode/gateway, one-shot attempt guard, pre-check prior attempt, no retries after ambiguous result, query-state action, and explicit warning gateway acceptance is not settlement.
- Batch commits: `04777a4` finance missing-value handling; `31ff138` strict financial-audit mutation validation; `6af2ec1` refresh/history after save.
- No tests, validation or deployment performed (per closure directive).

**B8-T02 — Partner backoffice operations (10/10):**
1. partner create/update/status; 2. contacts and primary-contact consistency; 3. contracts and transition rules; 4. engagements, assignment and status; 5. invoice creation/link validation; 6. bank transfer registration/duplicate reference; 7. transfer verification and overpayment guard; 8. campaign capacity/date/price integrity; 9. report delivery/email confirmation; 10. document upload/version/access and association integrity.
- **Task implementation status: 10/10 addressed in the backoffice actions (implementation-only; not runtime-verified).** Added strict calendar-date validation for contract periods; start/end ordering; finite bounded engagement amounts and local datetime validation; report period format/date-order checks; entitlement date parsing; campaign datetime format/order checks; active-partner guard before new contract, engagement, invoice, bank transfer, contact, report, campaign, entitlement or document operations; document parent ownership validation against partner account; document upload rollback when registration fails remains in place; campaign price/capacity/date invariants continue to be delegated to the database RPC as authoritative.
- Batch commits: `f1dbc24` contract/engagement/report/entitlement date validations; `5f1f242` campaign date window and document-parent ownership; `dceb05e` active-partner account guard.
- No tests, validation or deployment performed (per closure directive).

**B8-T03 — User, staff and access administration (10/10):**
1. user list/query states; 2. staff listing and role source; 3. activation/deactivation; 4. suspension/ban; 5. account recovery controls; 6. session/security actions; 7. staff removal/revocation; 8. owner/super-admin escalation protections; 9. audit and reason coverage; 10. revalidation of access after mutation.
- **Task implementation status: 10/10 addressed (implementation-only; not runtime-verified).**
  - User directory supports bounded search, type/status/access/association filters, pagination and explicit query-error handling.
  - Account activation, suspension and deletion-request review use the authoritative governance RPC; changes require a reason, prevent self-change and protect the last active Super Admin.
  - Password recovery uses the privileged email lookup and records the recovery event; account status changes revoke refresh sessions.
  - Staff directory has a Super Admin-only RPC exposing active and inactive staff for both revocation and restoration; role escalation is not offered by this surface.
  - Staff access changes use a dedicated RPC with row locking, compare-and-set semantics, self-revocation protection, last-Super-Admin protection, session revocation, immutable audit and required reason.
  - User/staff pages and dependent admin surfaces are revalidated after staff access changes.
- Commits: `cff1c9c` account audit failure state; `f302bd8` audited staff activation/revocation RPC; `c1b5710` staff server action; `2dce8b6` full active/inactive staff directory RPC; `7dfb8fe` staff governance UI/history; `320c2b6` inactive staff restoration visibility.
- No tests, validation or deployment performed (per closure directive).

**B8-T04 — Moderation and discovery governance (10/10):**
- Implementation evidence added: listing moderation now uses a Super Admin-only database RPC with row locking, an authoritative lifecycle map and mandatory 8–500 character reason. Immutable events capture actor, before/after status and reason; the Admin offer page exposes the decision history. Opportunity moderation now follows the same pattern: a Super Admin-only row-locked RPC independently enforces the lifecycle map, requires a reason, and writes actor/before/after/reason atomically to the immutable event history; the Admin opportunity surface captures and displays that reason. Owner notifications remain tied to committed listing status changes; deadline expiry is covered by the existing scheduled close migration.
- Commits: `28587dd` (listing lifecycle guard), `1aa1d61` (transition validation), `55ba647` (immutable listing history), `c7747ba` (owner notification), `5586339` (listing reason RPC), `d9e3669` (listing action RPC), `22fa009` (listing reason input), `d855c76` (listing history UI), `d3994be` (opportunity reason RPC), `5e83cd9` (opportunity action RPC), `5ae3f44` (opportunity reason/history UI).
- Company governance is already implemented through migration `20261124104500_f356_business_governance_transfer_archive_audit.sql` and `lib/admin/business-governance-actions.ts`: ownership transfer, visibility, archive/restore, mandatory reason, row locking, immutable audit and Super Admin RPC guards. The Admin company page exposes the operations and audit history. Profile/account state has a separate reasoned/immutable account governance audit in `20261124102553_f349_account_lifecycle_audit_and_profile_column_guard.sql`; do not rebuild these controls.
- Listing and opportunity moderation are implemented with row-locked lifecycle RPCs, mandatory reasons and immutable event history (`F3.62`/`F3.63`); opportunity application submission has transaction serialization and duplicate prevention (`F3.69`). Listing deadline closure and owner notification are already covered by existing migrations.
- Attachment upload failures are surfaced to the publisher and the advertised/server limits are aligned; compensating object cleanup remains best-effort. There is no anonymous abuse-report workflow; do not invent one without a product decision covering eligible targets, authentication, rate limits, evidence, retention and triage.
- **Remaining implementation gaps closed in this tranche:** company profile creation now uses a stable owner-scoped content fingerprint as its idempotency slug, so delayed retries recover the existing company/member association rather than creating a second company after a one-minute window. Opportunity creation validates invalid date values and uses its content fingerprint/time-window slug as an atomic retry guard. A Super Admin scan/cleanup page and API reconcile both `publication-media`/`publication_attachments` and `listing-media`/`listing_attachments`; only objects older than 24 hours and still unreferenced are eligible, Storage RLS repeats the no-reference/age guard at deletion, batches are bounded/rate-limited, and request/completion events are audited. Business ownership/visibility/archive/restore events now notify the affected current/previous owners without disclosing the private administrative reason.
- **Verification:** isolated PostgreSQL integration checks exercise governance notifications, reason privacy, per-user rate limits, both storage buckets, referenced-object protection, and the 24-hour grace period. The combined isolated PostgreSQL integration job passed on commit `620b9d5`, including the stable company-profile retry implementation. The full CI workflow also passed unit tests, TypeScript, lint and production build. This is CI evidence only, not a production Supabase migration/deployment. Anonymous abuse-reporting remains an explicit product decision, not a presumed missing feature.

**B8-T05 — Platform Services operations (10/10):**
- Implementation evidence: service request quote/status changes now go through a Super Admin-only row-locked RPC, preserve lifecycle transitions, and require an 8–500 character reason. Each administrative decision records actor, before/after status and before/after quote in a separate read-restricted audit table; the Admin centre displays the reasoned history. The existing status-event trigger continues to write requester history and notifications atomically. A Super Admin read policy exposes requester status history to the control plane, while business membership history visibility is restricted to management roles.
- Commits: `879e06c` (Super Admin service-request history visibility), `63fbac4` (reasoned quote/status RPC and audit table), `c4657f9` (server action uses RPC), `110dc4e` (Admin decision history/reason UI), `00bb4cf` (database transition map aligned with the canonical state machine); earlier lifecycle/atomic history remains in migrations `20261124180000_f372...` and `20261124220337...`.
- **New B8-T05 implementation:** request owners and authorised business managers can accept or decline a quoted service request from the client dashboard. The Super Admin-only RPC locks the request, verifies the actor against the requester/business-management relationship, permits responses only from `QUOTED`, requires a positive quoted amount for acceptance, and returns a harmless already-processed result on retries. The existing status-event trigger remains responsible for atomic status history and requester notifications. The UI explicitly states that quote acceptance is not payment and does not create or activate a paid service order. Isolated PostgreSQL checks cover authorised business-member acceptance, decline, duplicate acceptance, rejection of unauthorised actors, assignment/unassignment, immutable assignment history and rejection of inactive assignees. Full CI on `cb7859c` passed the SQL integration job, unit tests, TypeScript, lint and production build.
- **Additional B8-T05 implementation:** bespoke service requests can now be assigned/unassigned to active Super Admin operators. The database validates eligible assignees, locks the request, records before/after assignee and mandatory reason in the existing read-restricted admin event log, and timestamps the assignment. The Super Admin queue exposes the assignee selector and history; if the staff directory query fails, assignment is disabled rather than silently presenting an incomplete list. Isolated PostgreSQL checks verify assignment, unassignment, audit history and rejection of inactive assignees.
- **Task remains open** for a defined quote-expiry policy and any further execution/payment handoff required for bespoke requests. Existing status transitions already support accepted → in progress → completed/cancelled. Existing credit/M-Pesa platform-service order settlement and cancellation/refund flows remain separate and must not be conflated with accepting a bespoke quote.
1. service request queue; 2. request status guard; 3. quote/price; 4. requester acceptance/decline; 5. assignment/execution; 6. completion; 7. cancellation/expiry; 8. credit-payment boundary; 9. M-Pesa-payment boundary; 10. atomic/audit/notification and retry behavior.

**B8-T06 — Advertising operations (10/10):**
- Implementation evidence added: business promotion and advertising request updates load the authoritative current state, enforce allowed transition maps and compare-and-set against the prior state. Promotion activation additionally requires evidence of credit debit or M-Pesa settlement (`paid_at`); partner campaign transitions remain delegated to the database transition RPC, including settlement/date constraints. Draft promotion transition was aligned with the persisted lifecycle.
- Commits: `0190d52` (request/promotion transition guards), `6f03fc8` and `0a25ed9`/`19e7109` (settlement gate and status/type alignment).
- **Implementation evidence reconciled to 10/10:** business and partner campaign intake are backed by authenticated RPCs; product/slot contracts are enforced by F3.86/F3.87/F3.89; overlapping campaign capacity is serialised and bounded by F3.23/F3.74/F3.75; campaign date and inventory-pair constraints are enforced by F3.76/F3.79/F3.80/F3.93/F3.99/F4.00/F4.07/F4.08; reasoned Super Admin moderation is covered by F3.66/F3.67; credit and M-Pesa settlement are covered by the atomic purchase/settlement paths and F3.81; bank-transfer issuance, duplicate protection, 24-hour expiry/reconciliation and deferred activation are covered by F3.26F/F3.26H/F3.26L/F3.92/F3.95/F3.96/F4.12; pause/end/expiry reconciliation is covered by F3.69/F3.76/F3.79/F3.80/F3.93/F4.02; delivery events are deduplicated and checked against campaign eligibility by F3.70/F3.77/F3.78; and cancellation/refund evidence plus owner/partner status notifications are covered by F3.13/F3.82/F3.83/F3.88/F3.90/F3.98/F4.14.
- **Verification evidence:** CI suites `advertising-lifecycle`, `advertising-bank-transfer-lifecycle` and `advertising-event-atomicity` passed on commit `cb7859c`. These cover expiry reconciliation, the 24-hour bank-transfer lifecycle with linked financial records/idempotency, and delivery eligibility/deduplication. The full CI workflow also passed unit tests, TypeScript, lint and production build. Runtime verification against live campaign inventory, real settlement providers and actual delivery traffic remains separate from CI and has not been performed in this tranche.
- **Implementation status: 10/10 addressed; runtime/production verification remains a release gate.** No deployment was made.

1. business campaign intake; 2. partner campaign intake; 3. product/slot eligibility; 4. capacity; 5. date bounds; 6. moderation/review; 7. payment/credit settlement; 8. activation/pause/end; 9. telemetry/billing; 10. refund/cancel and audit/notification paths.

**B8-T07 — Support and service accountability (10/10):**
- Implementation evidence added: Super Admin support assignment sources eligible staff from the secured `admin_list_platform_staff()` RPC; the database independently rejects inactive/non-Super-Admin assignees. Assignment and status mutations now pass through Super Admin-only RPCs, require an 8–500 character reason, lock the ticket row and write the reason atomically into immutable operational history. The status RPC independently enforces the lifecycle map. The duplicated queue error branch was removed; dependent-query failures are surfaced rather than silently presented as complete metrics.
- The queue now uses exact-count pagination (50 records per page), retains active filters between pages and presents the true total separately from the page count. The admin action layer no longer relies on its former client-side status-transition check; the database RPC is authoritative.
- Commits: `c2dd65b` (secured staff lookup), `709fe20` (single accessible queue error state), `9c950ec` (database assignment guard), `7f885ac` (reasoned mutation RPCs), `6f21d4e` (server actions use RPCs), `5bf799e` (reason capture/display), `abe6fe3` (queue pagination), `fb4aba8` (responsive pagination), `6f637e8` (remove obsolete transition import), `4ff1801` (hide false zero queue totals on query failure).
- **B8-T07 priority triage added:** Super Admins can change ticket priority (Low, Normal, Medium, High, Urgent) with a mandatory 8–500 character reason. The database RPC independently checks Super Admin authority, validates the priority, locks the ticket and updates the reasoned immutable support event through the existing trigger. The support queue now exposes this action beside assignment and status controls.
- **B8-T07 SLA implementation added:** the Super Admin support queue now displays ticket age, last-update age, first-response deadline, remaining/overdue time, and a count of active tickets whose first-response target has elapsed. The internal first-response targets are Urgent 4h, High 8h, Medium 24h, Normal 48h, Low 72h, measured as elapsed clock hours from ticket creation to the first BACKOFFICE message. These are internal triage targets for queue management, not published or contractual customer response commitments. The SLA is calculated from the existing ticket/message records; no duplicate timer or separate mutable SLA state is introduced.
- **Durable notification failure visibility added:** new `notification_delivery_failures` ledger records the module, source function, resource reference, SQLSTATE and occurrence time for best-effort notification failures in partner M-Pesa failure, business M-Pesa confirmation and business/partner advertising status events. It deliberately stores no recipient IDs, private message text, payment secrets or raw database error messages. A Super Admin-only review page lists open/reviewed failures; acknowledgement requires a note and is audited with reviewer/time. Failure telemetry is strictly non-blocking and cannot roll back the payment or campaign status operation.
- Support message notifications remain transaction-coupled to the message insert: if the in-app notification insert fails, the message transaction fails visibly rather than silently losing the notification. This is not an external push/email delivery queue. Generic automatic retry is intentionally not offered because replaying payment/status notifications without a source-specific idempotency key could create misleading duplicates; the current review surface records analysis, not a replay.
- **Task remains open** for a source-specific retry/reconciliation workflow where genuinely asynchronous channels are introduced, and formal approval of whether internal SLA targets should become customer-facing service commitments.

1. ticket queue; 2. auxiliary profile/company lookup; 3. message thread; 4. event timeline; 5. assignment; 6. status transition; 7. response/resolution note; 8. SLA/ageing; 9. notifications; 10. incomplete-data/error state and safe retry.

**B8-T08 — Audit, finance action reasons and notification governance (10/10):**
- Implementation evidence: account governance uses immutable account audit records, reason-required administrative status changes, actor/target attribution, previous/next status, and a protected last-active-Super-Admin rule. Account and Partner-access revocation flows also preserve reasoned audit history. Canonical account audit notification wiring exists in the 25 Nov migration set. Listing moderation now also records immutable actor/before/after status events; this closes listing event integrity but does not yet provide an administrator reason field.
- Support assignment and status changes now capture mandatory reason, actor and before/after values in the operational event log via transaction-local context, atomically with the mutation. Listing moderation also records mandatory reason and immutable actor/before/after status events, exposed in the Admin moderation history. These are module-specific audit closures, not yet a canonical cross-module writer/event matrix.
- Task remains open pending canonical cross-module writer/event matrix, broader recipient/link privacy review, deduplication, delivery failure/retry and complete review surface.
1. canonical audit writer inventory; 2. critical-action reason; 3. actor attribution; 4. before/after state; 5. event integrity; 6. recipient matrix; 7. message/link privacy; 8. dedupe; 9. failed delivery/retry visibility; 10. history and admin review surfaces.

**B8-T09 — Configuration and security control surfaces (10/10):**
- Implementation evidence: the Super Admin route has a server-side fail-closed gate; sensitive account and staff directory RPCs enforce Super Admin identity and restrict execution grants; secrets are not rendered by these surfaces. Payment and Partner access controls remain separately governed by dedicated RPCs. On 04/12/2026, the M-Pesa configuration API added separate 60-read/20-write per-minute rate limits, trusted-proxy-only client identification with fail-closed behavior, and a 16 KiB JSON write-body limit (commit `3c35555`).
- Task remains open pending full route/action inventory and coverage, remaining rate-limit controls, storage policy review, configuration audit, system error reporting and removal/labeling of unsafe controls. The M-Pesa API hardening closes only that route's bounded-write/rate-limit items.
1. environment/secret state (without exposing secrets); 2. payment configuration; 3. feature/catalog settings; 4. role/RBAC source; 5. route/action guard consistency; 6. rate-limit settings; 7. storage access governance; 8. system-level error reporting; 9. auditability of configuration changes; 10. remove or clearly label unsafe/unimplemented controls.

**B8-T10 — Admin UX and consolidation (10/10):**
- Implementation evidence added: removed a confirmed duplicate block of `.operations` and `.table` CSS rules from the Super Admin users module; removed a duplicated support queue error branch. Loading and error segment boundaries already provide shared loading, retry and error fallback states.
- Commits: `eda0f52` (remove duplicate admin users layout rules), `709fe20` (remove duplicate support error branch).
- Task remains open pending broader duplicate navigation/style/code tracing and remaining accessibility/mobile consolidation.

1. loading states; 2. true-empty states; 3. error states; 4. retry paths; 5. forbidden states; 6. consistent Portuguese-MZ terms; 7. mobile layout; 8. keyboard/focus; 9. duplicate admin entry points/navigation; 10. stale/unused admin code removal after dependency tracing.

Central RBAC/server guards. Work queue/overview/SLA. User/account/session governance. Company/listing/opportunity moderation. Partner lifecycle. Service/ad/credit/payment backoffice. Atomic support. Canonical audit and reason-required critical actions. Event-recipient-message-link notification matrix.

### B9 — UX/config/legacy
Canonical tokens and shared UI primitives; migrate shells. Remove duplicate/unused CSS/components/navigation/routes only after dependency tracing. Distinguish loading/empty/error/forbidden/retry; eliminate silent errors as empty. PT-MZ vocabulary, mobile, keyboard/focus/accessibility. Consolidate env/config, dependencies and scripts after call-site review.

### B10 — Implementation 100%, then validation
Complete implementation, DB, RPC, UI, permissions, error handling, audit, notifications and docs before tests. After 100%, run integration/RLS/E2E, M-Pesa sandbox, storage, concurrency, accessibility, performance and smoke tests, fix failures and document acceptance. Deploy only after explicit approval. Until then, no tests, smoke tests, final validation or deploy.

## Findings already surfaced (not an exhaustive scan)
- Migration file count and ledger count differ (191 vs 206); exact-name mapping is unreliable because versions/names diverge. No mass cleanup authorized.
- private.partner_access_grants has RLS disabled in Supabase inventory; schema is private but privilege/exposure review is still critical. Do not enable RLS blindly without policy design.
- Notification overlaps already cleaned for service requests and opportunity applications; support notification ownership reconciled. Do not reintroduce duplicates.
- Old Partner multi-manager assumptions conflict with current single-active-user rule; mark superseded and remove runtime paths after dependency tracing.
- Historical CSS audit found repeated global styles, literal colors and !important; broad deletion without selector/call-site trace is unsafe.

## Progress accounting
Keep 89% as the prior provisional baseline until a comprehensive evidence-based recalculation. Count net closure of unique gaps, not migration counts or cleanup alone.

## E2E sweep — configuration, obsolete paths and product alignment (25/11/2026)

### Removed now-obsolete runtime code
- Removed the legacy custom M-Pesa HMAC webhook route, helper and test. The route expected custom headers/payload not established by the supplied Vodacom callback documentation and was not a valid provider listener.
- Removed the unused MPESA_MERCHANT_CODE example variable and its legacy explanation; current Open API routing uses MPESA_SERVICE_PROVIDER_CODE. M-Pesa remains sandbox-only.
- Partner account UI no longer queries/lists group managers or offers the placeholder for adding them. It shows the organization and current single authorized user instead.
- Partner opportunity authorization now accepts only owner; manager is no longer an active authorization path.

### Configuration/duplication findings
- The Next server client and isolated Deno Sandbox Edge Function have separate RSA/request transport implementations because they execute in different runtimes. This is retained intentional duplication for now, not a cleanup target until a runtime-compatible shared module can be introduced safely.
- The old /publicar-oportunidade route is a redirect to Contacts and is retained as a compatibility redirect, not active publishing functionality; deleting it would remove old-link handling.
- Migration ledger has 206 entries while repository has 191 SQL migration files. Exact name/version comparison shows divergence, but the set includes renamed/rebased historical migrations. Do not delete SQL files, reset ledger, or replay migrations. A content-and-effect reconciliation is still required.
- Supabase inventory reports private.partner_access_grants with RLS disabled, but read-only privilege checks show anon and authenticated have no USAGE on schema private and no SELECT/INSERT/UPDATE/DELETE table grants. This corrects the generic advisor exposure warning: direct API exposure was not found through those roles. Review remains a defense-in-depth item; do not enable RLS without a policy plan.
- Current trigger inventory shows several event, guard, notification and audit triggers on the same tables. Coexistence is not proof of duplication; keep guards/audit/history/notification functions distinct unless their effect is proven redundant.

### Product/business alignment actions
- Current single-user-per-Partner rule supersedes multi-manager assumptions. The Partner product document and implementation status were updated; old role labels are not a feature to re-enable.
- Partner Intelligence must be limited to factual activity indicators until external sources, methodology and privacy-safe aggregation exist.
- Marketplace remains interest/negotiation only; payment and delivery are external.
- Contests remain removed. Partner opportunities remain active product functionality.

### Work not yet safe to delete
Migration SQL/ledger history, old account roles stored in historical rows, financial callback audit tables/RPCs, and compatibility redirects remain until dependency, data-retention and operational-use tracing is complete. No broad deletion was performed.

## B8 — Super Admin intervention tranche (25/11/2026)

### Implemented
- The central Super Admin overview now captures query errors for its operational queue and alert counters instead of silently treating failed count queries as zero.
- If any of the overview's operational queries fail, the page displays a warning and suppresses the affected dashboard numbers as unavailable.
- The service-request list now distinguishes a failed query from a genuinely empty queue, avoiding a false “no requests” state.
- Executive analytics totals now render unavailable when their underlying count query fails; daily activity chart is suppressed if any of its four source queries fail rather than displaying an all-zero chart.

### Commits
- `ce3d0e3` — hide failed operational dashboard metrics instead of false zeros.
- `e115794` — distinguish service-request query errors from an empty queue.
- `7680ea9` — prevent analytics failures from appearing as zero totals or activity.

### Still open within B8
- Full Super Admin route/action inventory and review across all administrative modules is not complete.
- Confirm error-state handling for all admin subpages and mutation actions, including partner institutional backoffice, financial reconciliation, advertising, opportunities, support, users, and business governance.
- Review global audit coverage and required reasons for critical administrative actions; verify notification ownership and event-recipient matrix.
- Reconcile Admin navigation against the actual route set and product contract, including notification governance/system configuration.
- No tests, smoke checks, deployment, or final validation were run, in accordance with the implementation-only closure instruction.

### Additional B8 implementation
- Added a read-only, aggregate Super Admin Notifications page at `/dashboard/admin/notificacoes`; it reports volume, unread backlog, type distribution and daily volume without exposing recipient identifiers or notification bodies. Metrics use the server-only admin client and are unavailable if that client cannot be created; queries show an error state rather than zero.
- Added direct navigation links for Partner institutional management, execution control and reconciliation, and for the Notifications page, reducing the need to discover those routes through cross-links.
- Commits: `46463db` (notifications page), `7720229` (navigation), `d72a0c7` (Partner route links in navigation).

### B8 — Support queue error integrity (additional intervention)
- Central Support now captures query failures for company/profile lookup, ticket events, internal staff lookup, staff profiles and message threads. If any auxiliary query fails, a warning is shown and all queue metrics are suppressed to avoid implying complete/accurate counts.
- The main ticket query still distinguishes query failure from a genuinely empty queue.
- Commit: `48a4494` — report incomplete support data instead of false queue metrics.
- Remaining nuance: if auxiliary queries fail, ticket rows may still render, but related names/conversation/event detail can be incomplete. The warning is visible; B8 remains open until all admin surfaces/actions are reviewed.

### B8 — Advertising and company governance error-integrity tranche
- Advertising Admin now captures failures from campaign/request queries, event counters, partner catalogue and partner campaign history. When any query fails, derived counts and CTR are suppressed, a warning explains possible partial lists, and an empty-filter state is not shown as conclusive.
- Company governance now explicitly surfaces failure in the active-owner lookup; company data may still be present, but owner names/emails are marked as potentially unavailable rather than silently blank.
- Commits: `f539ebf` (advertising metrics/query error handling); `17a4123` (company owner lookup warning).

### B8 — Opportunity lifecycle history error visibility
- The Super Admin opportunity list now explicitly captures failures in the lifecycle-event history query and warns that the opportunity list may still render while the event history is unavailable.
- Commit: `06b0a6d`.


### B8 — Monetização: métricas de inventário e consultas parciais (25/11)
- A central de monetização deixa de exibir zero ou totais parciais como se fossem completos quando falham consultas de planos, promoções ou inventário de anúncios.
- Totais dependentes de consultas com erro agora mostram indisponível (—), com rótulos indicando catálogo/consulta incompleta; o aviso global de consultas falhadas permanece.
- Commit: `1e9478c`.
- Sem testes, validação final ou deploy.

### B8 — Reconciliação institucional: erro RPC não equivale a zero (25/11)
- A página de reconciliação institucional de parceiros agora oculta os totais de verificação quando o RPC falha e mostra a contagem por tipo como indisponível, em vez de renderizar zeros/contagens vazias.
- Commit: `8d73f80`.
- Sem testes, validação final ou deploy.

### B8 — Controlo institucional: falha na fila de acções (25/11)
- A página de controlo/continuidade de parceiros agora distingue a falha de consulta da lista de acções de relacionamento de uma fila realmente vazia e apresenta aviso de indisponibilidade; também alerta quando a lista de utilizadores internos não carrega, evitando campos de responsáveis interpretados como definitivos.
- Commit: `b44722c`.
- Sem testes, validação final ou deploy.

### B8 — Controlo institucional: erro da consulta de staff (25/11)
- A consulta de staff interno agora captura explicitamente o erro RPC e mostra aviso de indisponibilidade/incompletude na selecção de responsáveis, em vez de tratar o retorno nulo como lista vazia.
- Commit: `768b34c`.
- Sem testes, validação final ou deploy.

### B8 — Backoffice institucional: consultas auxiliares parciais (25/11)
- Gestão institucional agora captura erros das consultas auxiliares (contratos, execuções, pagamentos, documentos, contactos, relatórios, resumos financeiros, catálogo de publicidade, campanhas, staff, auditorias, documentos, eventos e benefícios) e exibe aviso global quando o conjunto está incompleto.
- Commits: `0b7663e` (captura de erros), `6881a22` (aviso visível no backoffice).
- Sem testes, validação final ou deploy.

### B8 — Additional implementation tranche (26/11)
- Security response headers were added globally in `next.config.ts`: HSTS, MIME sniffing protection, frame denial, strict referrer policy, restrictive permissions policy, DNS prefetch and same-origin opener isolation. No Content Security Policy was introduced because the complete script/style/third-party inventory has not yet been reconciled; a premature CSP could break legitimate flows.
- Opportunity moderation history now displays the recorded action reason. A failure in the lifecycle-event query is included in the page's incomplete-data warning rather than silently rendering an empty history.
- Support tickets now expose factual ageing (days since creation and last update). This is operational visibility only; it does not define or promise an SLA.
- Commits: `fd6b822` (global security headers), `0db925e` (opportunity reason/history error visibility), `a8c6bf9` and `f367e69` (support ageing and styling).
- No tests, validation, smoke checks or deployment performed.

### B8 — Publicidade: decisões administrativas justificadas (26/11)
- Os estados de campanhas empresariais e pedidos comerciais de publicidade passaram a ser alterados por RPC Super Admin com bloqueio de linha, transições autorizadas, verificação de liquidação antes de activar campanhas e justificação obrigatória.
- Foi criada a tabela `advertising_admin_events`, com leitura restrita ao Super Admin e histórico de actor, estado anterior/novo e motivo. A captura é transaccional com a alteração.
- O backoffice passou a exigir motivo para estas decisões e apresenta o histórico por campanha/pedido.
- Migration: `20261126100000_f366_reasoned_advertising_admin_actions.sql`; commits `76ad046` (RPC/auditoria), `912e1f2` (server actions), `baffc86` (formulários), `693bacc` (histórico).
- O fluxo de campanhas de parceiros continua a usar o RPC próprio e o histórico próprio; a inclusão de motivo nesse fluxo permanece uma intervenção distinta. Não foram executados testes nem validação da migration.

### B8 — Publicidade: governação das campanhas de parceiros (26/11)
- O RPC de moderação de campanhas de parceiros passou a exigir justificação, preservando a mesma máquina de estados, bloqueio de linha, validação de pagamento e regras de fim de campanha.
- O histórico imutável de campanhas de parceiros passou a guardar e apresentar a justificação administrativa, mantendo compatibilidade de leitura com eventos históricos sem motivo capturado.
- Migration: `20261126101000_f367_reasoned_partner_ad_campaign_moderation.sql`; commits `c74cd38` (RPC/eventos), `08899df` (server action), `3394db1` (histórico UI).
- Não foram executados testes ou validação SQL.

### B8 — Platform Services: integridade do orçamento após aceitação (26/11)
- A RPC administrativa de pedidos de serviço agora impede alterações ao orçamento depois de o pedido ser aceite ou entrar em execução/conclusão/cancelamento. A alteração permanece permitida nas fases de recepção, análise e orçamento.
- A regra é aplicada na base de dados sob bloqueio da linha e mantém o registo transaccional de motivo, actor e valores anterior/novo. A interface devolve mensagem específica quando o orçamento já está bloqueado.
- Migration: `20261126102000_f368_lock_service_quotes_after_acceptance.sql`; commits `5ef8314` (regra SQL) e `8693f61` (mensagem da acção).
- Não foram executados testes ou validação SQL.

### B8 — Consolidação adicional da publicidade (26/11)
- A governação de estados empresariais, pedidos de publicidade e campanhas de parceiros exige motivo administrativo e grava actor/estado anterior/novo no histórico. Os três fluxos usam RPCs protegidos e validam as transições na base de dados.
- O resumo de itens publicitários pendentes deixa de apresentar totais derivados de listas parciais quando alguma consulta falha; a interface identifica que a amostra é limitada a 100 registos por origem.
- Commit adicional: `0e8f81d` (ocultar resumo parcial em falha).
- Não foram executados testes, validação ou deploy.

### B8 — Oportunidades: submissão concorrente e prevenção de duplicados (26/11)
- A submissão/actualização de candidatura foi centralizada numa RPC transaccional. A operação verifica a oportunidade publicada e dentro do prazo, impede candidatura do próprio proprietário, valida o direito de representação empresarial e só permite editar candidaturas ainda em SUBMITTED.
- A chave natural oportunidade+candidato é protegida por advisory transaction lock antes da leitura/inserção, evitando a corrida de duas primeiras submissões simultâneas que antes podia terminar num erro de unicidade genérico.
- A acção de servidor deixou de fazer a sequência vulnerável de consulta seguida de insert e passa a traduzir os resultados da RPC em respostas específicas.
- Migration: `20261126103000_f369_atomic_opportunity_submission.sql`; commits `dc74da6` e `03227bf` (RPC e serialização), `bb060b6` (server action).
- Não foram executados testes ou validação SQL.

### B8 — Segurança de APIs administrativas (26/11)
- A API de leitura e intervenção sobre divergências de auditoria financeira passou a aplicar limites separados de frequência (60 leituras/minuto; 20 escritas/minuto), mantendo a autorização Super Admin já existente.
- O endpoint de escrita rejeita corpos com Content-Length superior a 16 KiB antes de interpretar o JSON. A protecção de rate limit mantém comportamento fail-closed quando o endereço do cliente não pode ser obtido do proxy configurado.
- Commit: `634c5d3`.
- Não foram executados testes ou validação.

### B8 — Integridade dos anexos de oportunidades (26/11)
- A interface já não apresenta como concluída uma publicação com ficheiros seleccionados que falharam no upload: a oportunidade permanece publicada, mas o utilizador recebe aviso específico de que os anexos não foram associados.
- O limite efectivo do servidor foi alinhado com o limite anunciado no formulário: 10 ficheiros, até 10 MB cada.
- Commits: `fd10ca2` (detecção e sinalização), `22f3566` (mensagem ao utilizador), `305e5a7` (limite coerente).
- A limpeza compensatória de objectos após falha continua a ser best-effort; uma falha de remoção não foi convertida ainda numa fila durável de recuperação. Não foram executados testes.

### B8 — Transparência de moderação para titulares (26/11)
- O histórico de oportunidades na área do titular passou a apresentar a justificação da decisão administrativa, quando exista.
- As notificações de alteração de estado de oportunidades e ofertas passaram a incluir a justificação capturada pela mesma transacção de moderação. Alterações sem motivo administrativo continuam sem texto de justificação.
- Migration: `20261126104000_f370_moderation_reason_notifications.sql`; commits `48acea3` (histórico do titular) e `0db51d3` (notificações).
- Não foram executados testes ou validação SQL.


### B8-T04 reconciliation — 04/12/2026

The prior open-item wording incorrectly described company/profile reasoned governance as unimplemented. The source now records the existing F3.56 business governance and F3.49 account lifecycle controls, and narrows the remaining work to durable attachment recovery and the duplicate/invalid submission review; owner notifications have since been implemented in a migration pending application. No anonymous abuse-report workflow is to be added without an explicit product/retention policy. This reconciliation does not close B8-T04 or change the 89% control baseline.


### B8-T09 update — 04/12/2026

M-Pesa Super Admin configuration GET/PUT now have distinct rate limits (60 reads and 20 writes per minute), fail-closed handling when trusted proxy/rate-limit infrastructure is unavailable, and a 16 KiB body cap. See `docs/b8-t09-configuration-security-inventory-2026-11-26.md`. This is a route-specific closure only; T09 remains open until all administrative routes/actions and Storage/configuration controls are inventoried and reconciled. No tests or deploy were performed.


### B8-T04 update — 04/12/2026 (owner notification implementation)

Added migration `20261204150000_b8_t04_business_governance_owner_notifications.sql`. The immutable F3.56 business governance audit now emits in-app notifications in the same database transaction: ownership transfer notifies both previous and new owners; visibility, archive and restore notify the current owner. Notifications disclose the resulting action only; internal administrative reasons are deliberately excluded. This is implementation evidence only until the migration is applied to the intended Supabase environment and delivery/RLS behavior is verified. B8-T04 remains open for durable attachment recovery and the remaining duplicate/invalid entry-point review. No database migration was applied and no deployment was performed.

### Deployment discipline — milestone-only publication

Work continues on `closure/m1-b8`; this branch is not the production branch. Vercel Preview Deployments have been disabled for the project to prevent ordinary feature-branch pushes from creating preview deployments. Production deployment remains associated with the configured production branch (`main`); therefore, no changes are to be merged or pushed to `main` except as part of an explicitly approved milestone release. Vercel Deployment Policies could not be enabled because the project is on Hobby and that feature requires Pro/Enterprise. This is a controlled workflow, not a hard technical lock on production pushes.


### B8-T04 update — 04/12/2026 (attachment recovery and duplicate submission controls)

- Live Supabase inspection confirmed that both `publication-media`/`publication_attachments` and `listing-media`/`listing_attachments` exist, RLS is enabled on the metadata tables, and both buckets and tables currently contain zero objects/rows. Both buckets are public with a 10 MB object limit and MIME allowlists aligned to their upload validators. The polymorphic publication attachment table has no resource foreign key, so resource deletion cannot rely on cascading cleanup.
- Added `app/api/admin/storage/publication-orphans/route.ts` and `app/dashboard/admin/armazenamento/page.tsx`, with the client component `components/admin/publication-orphan-cleanup.tsx`. Super Admins can scan and explicitly remove unreferenced objects from both publication-media and listing-media older than 24 hours. The API revalidates each bucket/path, age and absence of a metadata row immediately before removal through database-backed RPC and Storage RLS controls, caps batches, rate-limits requests per Super Admin, and writes request/completion audit events. This is a manual, repeatable recovery control; it is not an automatic scheduled worker.
- Opportunity creation now rejects non-empty invalid date inputs instead of silently converting them to null. A content fingerprint plus one-minute bucket produces a unique slug so concurrent/retried identical submissions resolve to the original opportunity rather than creating duplicates. Duplicate handling checks attachment metadata before reporting success when files were selected.
- B8-T04 remains open pending code/build verification, a safe end-to-end test of scan and cleanup in a non-production environment, migration application and notification delivery verification, and the remaining company-profile/listing-media entry-point review. Production data currently showed no publication attachment objects or metadata rows, so no cleanup was executed.


### B8-T04 update — company-profile entry-point review

The business create action now derives a bounded idempotency slug from the authenticated owner and submitted profile fields, preventing rapid retries from creating duplicate profiles while still permitting later intentional registrations. A retry recovers the owner membership if the original request created the business but failed before completing the membership insert. Website/logo/cover URLs are restricted to HTTP(S); portfolio image URLs are validated before any update, titles are length-limited, and repeated portfolio URLs are deduplicated without collapsing case-sensitive URL paths. This code remains pending CI/build and controlled integration verification.
