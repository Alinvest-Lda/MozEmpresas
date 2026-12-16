# B8 — Implementation closure record (26/11/2026)

**Status:** implementation tranche closed at code/documentation level; runtime verification, QA, E2E, migration execution and deployment are NOT performed and remain explicitly outside this record. This is not production acceptance.
**Control percentage:** remains fixed at 89%, per the established instruction. No recalculation is made in this record.

## Closure scope and evidence
- **T01 Finance/monetisation:** financial controls, reconciliation, strict audit mutations, missing-data states, sandbox payment distinction and retry safety.
- **T02 Partner backoffice:** active-partner guards, chronology/amount checks, parent-document ownership and campaign constraints.
- **T03 Accounts/staff/access:** paginated directory and reasoned, audited staff revocation/restoration; self and last-active Super Admin safeguards.
- **T04 Moderation/discovery:** listing and opportunity row-locked state RPCs, required reasons, immutable history; concurrent application submission serialized; attachment failure surfaced to publisher and server/form limits aligned. Business-profile governance remains through existing audited controls. No separate anonymous abuse-report product was invented without product/retention policy.
- **T05 Platform Services:** row-locked reasoned status/quote admin; lifecycle map; quote locked after acceptance; existing order lifecycle, credit/M-Pesa separation, idempotent checkout, reconciliation and compensating adjustment paths remain in place. Internal service request vs paid order are distinct flows.
- **T06 Advertising:** reasoned admin status changes for business promotion/requests and Partner campaigns; row locking and transition guards; activation settlement gate; capacity and campaign lifecycle/refund rules remain in existing migrations; incomplete query totals suppressed.
- **T07 Support:** reasoned assignment/status mutation; assignment guard; pagination/error handling; private message notification content protected; factual age visibility. No SLA promise or invented target is added. SLA target-setting remains a business policy decision, not a silently assumed value.
- **T08 Audit/notification governance:** module event ownership and privacy matrix documented in docs/b8-audit-notification-matrix-2026-11-26.md; critical administrative actions require reason in covered modules; user-facing moderation reason is limited to relevant owner notifications. This is an implementation inventory, not delivery verification.
- **T09 Configuration/security:** inventory documented in docs/b8-t09-configuration-security-inventory-2026-11-26.md; security response headers added; financial audit endpoint rate limits; admin writes bounded; secrets remain server-only; no premature CSP, migration-history reset or blind RLS changes.
- **T10 Admin UX/consolidation:** confirmed duplicate CSS and support branch removed; navigation entry points added; admin error/empty-state integrity addressed across audited surfaces. Broader selector/navigation consolidation is deferred to B9 after call-site tracing to avoid unsafe mass deletion.

## Required caveats retained
1. No test, CI, SQL execution/verification, RLS/advisor, E2E, accessibility, smoke check, or deploy was run.
2. Migrations in this tranche are committed to main but not asserted applied to the project database.
3. No formal Support SLA has been agreed; ageing is factual only.
4. No anonymous abuse-reporting workflow was added. This requires product decisions on eligible entity types, authentication, rate limits, retention, evidence/media, and triage dispositions.
5. Attachment cleanup after failed upload remains best-effort; no durable worker/queue is claimed.
6. Broad migration-ledger reconciliation and obsolete artifact deletion remain unsafe without content/effect tracing.
7. CSP remains intentionally absent pending third-party/script/style inventory.

## Implementation commits in the 26 Nov tranche
- fd6b822, 0db925e, a8c6bf9, f367e69
- 76ad046, 912e1f2, baffc86, 693bacc, c74cd38, 08899df, 3394db1, 0e8f81d
- 5ef8314, 8693f61, dc74da6, 03227bf, bb060b6, fd10ca2, 22f3566, 305e5a7, 48acea3, 0db51d3, 634c5d3
- e63663e — suppress service-payment reconciliation metrics on RPC failure.
- 80b31c7 — B7 execution programme started.
- f7d2cd8 — audit/notification matrix.
- 884b751 — configuration/security inventory.

## Handoff
B8 is closed for implementation bookkeeping only. B9/B10 QA and validation remain gated by explicit authorization. B7 partner workspace closure programme is active in docs/b7-partner-workspace-closure-2026-11-26.md; B7-T01 has begun and has three committed error-integrity fixes.

## Actualização de execução — 16/12/2026: CI, Storage E2E e gestão de acessos

**Evidência confirmada na `main`:**
- Commit de referência: `9aef56df8979a8e376af4949139e386e89132e98`.
- CI `49900043982`: sucesso integral. Os 13 jobs passaram, incluindo `validate` (auditoria, testes unitários, typecheck, lint e build), `migration-hardening`, ciclos de publicidade/pagamentos, governação, M-Pesa, histórico de serviços e `private-media-storage-http-e2e`.
- Branch protection guard `49900043987`: sucesso no mesmo commit.
- A falha de inicialização PostgreSQL foi resolvida substituindo as referências de imagem `postgres:16` pelo mirror público `public.ecr.aws/docker/library/postgres:16`; os testes não foram removidos nem enfraquecidos.
- O teste HTTP de Storage executou num Supabase local isolado, com Auth e objectos reais do serviço: uploads anónimos e cross-tenant recusados, download do titular permitido, leitura/URL assinado por terceiro recusado, expiração do URL, remoção controlada e compensação de objecto quando a inserção de metadados falha.
- As migrações de convites e administração de membros foram aplicadas ao Supabase ligado e constam do ledger:
  - `20261216200550 atomic_business_invitation_lifecycle`
  - `20261216204404 restrict_business_member_management_to_admins` (ficheiro versionado `20261216200551_restrict_business_member_management_to_admins.sql`).
- Verificação read-only confirmou as policies UPDATE/DELETE limitadas a owner/admin, a função `private.user_administered_business_ids()` como SECURITY DEFINER com `search_path=''`, EXECUTE para authenticated e ausência de EXECUTE para anon. Um ensaio read-only com UUID sintético sem membership devolveu zero empresas; nenhum dado operacional foi alterado.

**Limites que permanecem:**
- O teste Storage usa Supabase local isolado; não é teste com utilizadores reais nem com dados de produção.
- Não foi executado cross-tenant E2E entre duas organizações Parceiro activas no ambiente ligado, porque não há identidades de teste autorizadas para esse cenário.
- Não foi realizado pagamento M-Pesa real nem validado callback financeiro real do operador.
- A migração de gestão de membros foi aplicada, mas não se declara o M1 globalmente fechado: permanecem os gates de E2E autenticado de serviços, publicidade/pagamentos, duas organizações Parceiro e reconciliação operacional das dependências externas.
- Não foi criado marcador `.vercel-release` nem iniciado deployment Vercel; esta entrega alterou CI, testes e esquema, não o código de runtime publicado.

**Decisão:** fechar a tranche técnica de convites/administração de membros e a validação automatizada associada. Manter M1/B8 aberto até os E2E autenticados e as dependências externas acima estarem demonstrados. O bypass do ruleset permanece intencional e deve ser revisto apenas no gate final do produto (issue #13).
