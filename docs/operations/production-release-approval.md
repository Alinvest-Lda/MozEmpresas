# Controlo de aprovação para publicações em produção

## Regra operacional

- O Vercel não deve publicar automaticamente a partir de pushes Git.
- O workflow `.github/workflows/production-release.yml` só pode ser iniciado manualmente (`workflow_dispatch`) na branch `main`.
- A validação (audit, testes, TypeScript, lint e build) tem de terminar com sucesso antes de o job de publicação ficar disponível.
- O job de publicação usa o ambiente GitHub `production`. O GitHub deve suspender o job até um revisor autorizado aprovar.
- O job cria primeiro um deployment de produção sem atribuir domínios, verifica-o e só depois promove exactamente esse deployment.
- A publicação exige confirmações explícitas de compatibilidade do esquema remoto e de um ponto de recuperação recuperável, com restauro validado.
- A publicação falha fechada se a reconciliação do histórico/efeitos das migrations, a compatibilidade do esquema ou a evidência de recuperação não estiverem marcadas como verificadas no ambiente GitHub `production`.
- **Não executar actividades em branches pagas.** Não criar branches Supabase pagas nem ambientes de desenvolvimento que gerem custos recorrentes; usar a `main`, CI com PostgreSQL isolado e ambientes gratuitos. Esta regra não autoriza escritas em produção.

## Configuração obrigatória no GitHub

Em **Settings → Environments → New environment**, criar/editar o ambiente `production` e configurar:

1. **Required reviewers**: seleccionar pelo menos um responsável técnico autorizado que tenha acesso ao repositório.
2. **Prevent self-review**: activar para impedir que quem iniciou o workflow aprove a própria publicação, se existir um segundo responsável disponível. Se a política exigir que o próprio responsável que inicia também aprove, manter desactivado conscientemente.
3. **Deployment branches and tags**: permitir apenas `main`.
4. **Administrator bypass**: desactivar a possibilidade de contornar as regras, quando a opção estiver disponível.
5. Adicionar a variável de ambiente `PRODUCTION_APPROVAL_GATE=enabled`.
6. Adicionar o segredo de ambiente `VERCEL_PRODUCTION_RELEASE_TOKEN`.
7. Manter as variáveis de ambiente abaixo sem valor até existirem provas reais; só então definir o valor exacto `verified`:
   - `PRODUCTION_DB_SCHEMA_COMPATIBILITY`: preflight read-only confirma todos os objectos, colunas, RPCs, grants, RLS e políticas exigidos pelo commit exacto.
   - `PRODUCTION_DB_MIGRATION_RECONCILIATION`: histórico remoto e efeitos SQL foram reconciliados sem inferência por nomes/timestamps.
   - `PRODUCTION_DB_RECOVERY_VERIFIED`: existe backup/PITR recuperável e foi validado um restauro.

**Importante:** o segredo tem de existir apenas no ambiente `production`; não o criar como segredo do repositório nem como variável pública. O workflow falha fechado se a variável de aprovação ou o segredo de ambiente estiverem ausentes.

## Configuração Vercel

- Project: `moz-empresas`
- Team: `team_ON7iOQCPtuCYrUFzG5RDrFF2`
- Project ID: `prj_z8qIkzuCaHY2olVGS6qXIyj4adrY`
- A configuração `git.deploymentEnabled=false` em `vercel.json` deve permanecer activa.
- Criar um token Vercel apropriado e guardá-lo apenas como `VERCEL_PRODUCTION_RELEASE_TOKEN` no ambiente protegido do GitHub.

## Como autorizar uma publicação

1. Confirmar que o commit pretendido está em `main` e que o CI está verde.
2. Em **Actions → Production release (explicit approval) → Run workflow**, seleccionar `main` e confirmar o pedido.
3. Assinalar também as confirmações de compatibilidade da base de dados e de recuperação apenas quando existirem provas verificadas. Não assinalar enquanto o gate de backup/PITR estiver reprovado.
3. A validação é executada primeiro.
4. O job `release` fica suspenso no ambiente `production`.
5. O responsável técnico abre **Review deployments** e escolhe **Approve and deploy**.
6. Só depois da aprovação o workflow acede ao segredo Vercel, prepara o deployment de produção sem domínios, verifica-o e promove esse mesmo build.

## Limites do controlo

O controlo bloqueia publicações automáticas por Git e centraliza as publicações autorizadas no workflow. Um utilizador que mantenha permissões de deployment directamente na Vercel e possua credenciais próprias ainda pode tentar publicar fora do GitHub Actions. Para uma barreira organizacional completa, limitar os membros com permissão de deployment na equipa Vercel e revogar tokens pessoais/CI antigos que não sejam necessários.

## Exceções de RPC pública identificadas na auditoria

- `public.partner_access_validate(text)` foi transferida para execução exclusivamente pelo `service_role`. A Server Action calcula o SHA-256 do token e consulta a RPC através do módulo `server-only`; o token nunca é enviado ao PostgREST público. O fluxo de activação pré-autenticação continua disponível sem expor a função.
- `public.home_ad_slots()` era uma RPC antiga sem utilização identificada no fluxo actual da página inicial. A página usa `PublicAd` e a rota server-side `/api/ads/decision`. A migração `20261216150000_revoke_legacy_public_home_ad_slots.sql` restringe a função antiga ao papel `service_role`.
- `get_ad_decision` e `record_ad_interest` também ficam restritas a `service_role`; a entrega pública continua disponível pela rota API com rate limiting.

## Passwords comprometidas

A protecção de passwords comprometidas do Supabase Auth é uma configuração de Auth, não uma migração SQL. A auditoria confirmou que está desactivada. Activar em **Supabase Dashboard → Authentication → Settings / Password Security → Leaked password protection**. O Supabase documenta que esta funcionalidade usa a verificação Pwned Passwords e está disponível em planos Pro ou superiores. Confirmar a disponibilidade do plano antes de considerar o aviso encerrado.

## Resultado da auditoria de grants e plano Supabase

- As 11 tabelas públicas com RLS activo e sem políticas não concedem SELECT, INSERT ou UPDATE a `anon` nem a `authenticated`. O linter não deve ser tratado como prova de exposição quando os privilégios directos estão ausentes.
- O linter ainda assinala 64 funções administrativas `SECURITY DEFINER` executáveis por `authenticated`. As funções foram inspeccionadas e incluem verificações internas de identidade e papel administrativo; não revogar em bloco sem migrar os respectivos consumidores e testar todos os fluxos administrativos.
- A organização Supabase está actualmente no plano Free. A documentação Supabase indica que a protecção contra passwords comprometidas (Pwned Passwords) só está disponível no Pro ou superior. Este aviso permanece uma dependência de plano, não uma alteração SQL pendente.

## Verificação operacional — 16/12/2026

- CI do commit `2cc2f93842d3565edce9e0e56c85687fa397363c`: execução `49800468231`, todos os cinco jobs concluídos com sucesso (validate, migration-hardening, advertising-lifecycle, advertising-bank-transfer-lifecycle e advertising-event-atomicity).
- O workflow de publicação passou a exigir uma execução CI concluída com sucesso para o SHA exacto que se pretende publicar, antes da validação/build de release.
- As quatro migrações de endurecimento foram aplicadas à base de dados ligada ao projecto: RPCs publicitárias server-only, limpeza de rate limits, revogação da RPC antiga de anúncios e validação de convites server-only.
- Verificação posterior em produção: as quatro RPCs e a função de limpeza não podem ser executadas por `anon` nem `authenticated`; permanecem disponíveis a `service_role`. O job `pg_cron` `mozempresas-cleanup-public-rate-limits` ficou registado para execução diária.
- O Security Advisor deixou de listar as quatro funções públicas anteriores; permanecem 60 funções administrativas `SECURITY DEFINER` executáveis por `authenticated`, sujeitas a revisão por consumidor/role e não a revogação indiscriminada. A protecção de passwords comprometidas continua desactivada.
- A configuração `git.deploymentEnabled=false` está presente em `vercel.json`. A tentativa de configurar uma política adicional de origens de deployment através da API Vercel devolveu `403 pro_plan_required`; essa camada exige Vercel Pro/Enterprise. Não foi alterada a protecção SSO existente.
- Não foi criada nem promovida qualquer deployment nesta intervenção. A publicação continua dependente de workflow manual, CI verde, ambiente `production`, aprovação obrigatória configurada no GitHub e segredo de ambiente.

SHA de `main` no momento desta actualização: `6a14b0a8c010d632b1f06045f239ffb923a78f88`.
