# Libertação integrada B8-T05 + B6 — MozEmpresas

> **Substituído em 31/12/2026** por `production-database-release.md`. As 20 migrações deste pacote já constam do registo de produção; não o executar.

**Projecto:** `zikjvjzbbfzrelbkaaci`  
**Estado:** preparado para revisão final; bloqueado para produção até autorização explícita.  
**Regra:** nenhuma migration, reparação do histórico, alteração de grants/RLS, publicação de Edge Function ou deploy Vercel é autorizada por este documento.

## 1. Baseline remoto verificado

Na reconsulta read-only de 21/12/2026, a cabeça do histórico remoto é:

- `20261219100203_b9_marketplace_progress_state_machine`.

Efeitos ausentes confirmados no catálogo remoto:

- B8-T05: as seis versões, as RPCs de decisão/conclusão, a tabela de entregas e a coluna de validade de proposta.
- B6: as treze versões, metadados e bucket de comprovativos de parceiros, guard de upload, protecções de estorno, triggers/índices de ledger, revogações de escrita directa na carteira e RPCs de ciclo de compra de créditos.
- A `service_role` mantém privilégios directos de INSERT/UPDATE na carteira e UPDATE/DELETE no ledger; as protecções locais ainda não estão activas no remoto.

Também foi confirmado que `private.partner_access_grants` continua sem RLS activo, embora não conceda SELECT/INSERT/UPDATE/DELETE directo a `anon` ou `authenticated` e não tenha políticas. A migration local `20261217190000_b8_private_partner_access_grants_rls.sql` tem timestamp anterior à cabeça remota e não consta do histórico; não será reaplicada nem será reparado o histórico. Foi criada uma migration forward-only `20261221230000_b8_private_partner_access_grants_rls_forward.sql`, que repõe apenas o efeito de RLS sem políticas, mantendo o acesso por funções SECURITY DEFINER. A migration foi adicionada à sequência e ao CI.

Esta confirmação é específica aos objectos consultados. Não substitui a reconciliação semântica integral de todas as migrations locais/remotas.

## 2. Sequência de aplicação — ordem obrigatória

A sequência respeita os timestamps e as dependências funcionais. B8-T05 tem de anteceder B6 porque as suas versões são anteriores às migrations B6 e a cabeça remota termina em `20261219100203`.

### Etapa A — B8-T05 (seis migrations)

1. `20261219100204_b8_t05_requester_quote_decision.sql`
2. `20261219110000_b8_t05_assignment_notifications.sql`
3. `20261219120000_b8_t05_service_request_delivery.sql`
4. `20261219130000_b8_t05_assignee_execution_start.sql`
5. `20261219140000_b8_t05_service_request_safe_retries.sql`
6. `20261219150000_b8_t05_service_quote_validity.sql`

### Etapa B — B6 (treze migrations)

1. `20261221100000_guard_credit_purchase_manual_settlement.sql`
2. `20261221105000_b6_partner_bank_transfer_proof_upload.sql`
3. `20261221120000_b6_require_partner_bank_transfer_proof.sql`
4. `20261221130000_b6_clear_stale_partner_payment_proof.sql`
5. `20261221140000_b6_guard_partner_refund_reference_collision.sql`
6. `20261221150000_b6_reconcile_payment_before_partner_refund.sql`
7. `20261221160000_b6_partner_refund_ledger_idempotency.sql`
8. `20261221170000_b6_credit_refund_source_reconciliation.sql`
9. `20261221180000_b6_credit_ledger_append_only.sql`
10. `20261221190000_b6_wallet_balance_rpc_only.sql`
11. `20261221200000_b6_credit_purchase_payment_method_guard.sql`
12. `20261221210000_b6_mpesa_credit_purchase_end_to_end.sql`
13. `20261221220000_b6_partner_proof_single_upload_guard.sql`

### Etapa C — endurecimento forward-only (uma migration)

14. `20261221230000_b8_private_partner_access_grants_rls_forward.sql` — activa RLS em `private.partner_access_grants`, sem políticas de cliente e sem alterar grants. Não reaplica nem altera o histórico da migration antiga.

**Dependências críticas B6:**
- B6.1 exige que o objecto do comprovativo exista no bucket privado `payment-proofs` antes da aprovação manual de transferência de compra de créditos. Esse bucket/fluxo é distinto do bucket `partner-payment-proofs` criado por B6.2.
- B6.3–B6.6 reescrevem RPCs existentes por âncoras SQL exactas. O preflight tem de confirmar cada âncora no texto remoto imediatamente antes da janela.
- B6.7–B6.8 abortam perante duplicados de estorno; não eliminar nem reconciliar linhas automaticamente.
- B6.9–B6.10 retiram escrita directa de `service_role`; as RPCs SECURITY DEFINER existentes têm de continuar a operar e ser testadas depois.
- B6.11–B6.12 separam a iniciação M-Pesa do estado de callback e da confirmação transaccional; não creditar a carteira com base apenas num callback recebido.
- B6.13 serializa uploads concorrentes e depende da tabela Storage e das políticas criadas em B6.2.

## 3. Gate antes de qualquer escrita

Todos os pontos abaixo são obrigatórios:

1. Aprovação explícita do proprietário para a janela e para o âmbito exacto B8-T05 + B6.
2. Confirmar que o projecto alvo é `zikjvjzbbfzrelbkaaci`.
3. Guardar o output integral de `supabase migration list --linked`.
4. Reexecutar `scripts/ops/b8-t05-production-preflight.sql` e `scripts/ops/b6-production-preflight.sql`, statement a statement, contra o estado imediatamente anterior à mudança. O primeiro deve confirmar que nenhuma versão B6 foi aplicada antes de B8-T05; o segundo deve mostrar as seis versões B8-T05 registadas antes de iniciar B6 e o estado actual de RLS/grants de `private.partner_access_grants`.
5. Confirmar que a cabeça remota permanece `20261219100203`, que nenhuma das 20 versões alvo está registada e que todas as dependências e âncoras permanecem válidas.
6. Reconciliar todos os identificadores locais/remotos divergentes por conteúdo e efeito. A diferença de timestamps/nome não pode ser usada como prova de migration pendente nem como autorização para `migration repair`.
7. Rever o SQL exacto das 20 migrations e confirmar ausência de alterações concorrentes.
8. Confirmar backup/PITR recuperável anterior à primeira migration, retenção, ponto de restauro, acesso e prova de recuperação. **Estado actualizado em 21/12/2026:** o proprietário confirmou que a questão da recuperação está resolvida e instruiu a remoção deste bloqueio. Este ponto deixa de ser tratado como impedimento activo. Preservar a evidência de recuperação disponibilizada pelo responsável no pacote operacional da janela.
9. Executar CI E2E das duas tranches no SHA exacto que será libertado, incluindo `partner-read-rpcs-tenant-isolation`. **Execução `50844026511` no commit `c38efa1b906b8fbc5768cb447e788cb724a6513e`: 24/24 jobs aprovados**, incluindo isolamento de duas organizações nas seis RPCs e build de produção.

Se qualquer condição falhar, parar sem escrever na base de dados.

## 4. Aplicação controlada

- Aplicar as migrations individualmente pela ordem acima, através do mecanismo normal de migrations, sem `db push` global e sem `--include-all`.
- Após cada migration, confirmar que a transacção terminou e que a versão foi registada.
- Se uma migration falhar, parar imediatamente; não executar as seguintes.
- Não editar manualmente `supabase_migrations.schema_migrations`.
- Não usar `migration repair` sem equivalência comprovada, revisão independente e autorização explícita.
- Não executar deploy Vercel como parte implícita da aplicação SQL. A compatibilidade da aplicação com as novas RPCs deve ser verificada e a publicação autorizada separadamente.

## 5. Verificações posteriores

Executar, statement a statement:

- `scripts/ops/b8-t05-production-postflight.sql` — agora valida sequência, RPCs, RLS/grants de entregas e trigger de histórico.
- `scripts/ops/b6-production-postflight.sql` — valida comprovativos/Storage, guards, índices de idempotência, imutabilidade do ledger e privilégios da carteira.

Depois executar smoke tests autenticados e não destrutivos:
- Executar `scripts/ci/verify-partner-access-security.sql` em modo read-only para confirmar as seis RPCs de leitura Parceiro: membros, perfil, métricas, campanhas, catálogo de produtos (incluindo elegibilidade de créditos por conta) e direitos. Esta verificação é estrutural; o E2E de dados A/B continua a ser um gate separado.
- Solicitante aceita/recusa/cancela pedido; utilizador não solicitante é recusado.
- Atribuição gera notificações; apenas responsável inicia; conclusão genérica sem entrega é recusada; entrega idempotente.
- Proposta expirada não pode ser aceite.
- Comprovativo de parceiro é privado, associado a membro activo e não confirma pagamento.
- Segundo upload para a mesma ordem é recusado; comprovativo antigo é limpo quando a tentativa é substituída.
- Estorno só é aceite após pagamento confirmado e referência externa não colide com recolhas.
- Ledger recusa UPDATE/DELETE; carteira recusa DML directo de `service_role`, mantendo operações autorizadas pelas RPCs.
- Compra de créditos só liquida após confirmação transaccional válida; método bancário não entra na RPC M-Pesa; callbacks não confirmados não creditam a carteira.
- Verificar logs, falhas de notificações e reconciliação dos saldos sem usar dados reais como fixtures.

Guardar resultados, timestamp, cabeça de migration, SHA, execução CI e evidência do backup.

## 6. Recuperação

Não existe rollback automático recomendado para estas tranches. Se houver falha:
- Parar a sequência e preservar o erro, estado da migration, catálogo e logs.
- Se a migration falhou dentro de transacção e não foi registada, corrigir em branch, testar e submeter nova revisão antes de repetir.
- Se parte da sequência já foi aplicada, manter o estado aplicado e preparar migration correctiva forward-only, testada em CI.
- Não apagar histórico, não remover dados válidos e não reverter funções manualmente.
- Em incidente de dados, suspender apenas operações afectadas e avaliar PITR/backup com o responsável e decisão do proprietário.
- Qualquer correcção ou recuperação em produção requer autorização explícita.

## 7. Estado actual e limites

- CI B8-T05/B6 + RLS forward-only: execução `50844026511` aprovada, 24/24 jobs, incluindo E2E multi-tenant e build.
- E2E Parceiro: duas organizações distintas validadas nas seis RPCs de leitura; job `partner-read-rpcs-tenant-isolation` passou.
- Produção: preflight read-only confirma que os efeitos B6 e B8-T05 estão ausentes. O proprietário declarou resolvida a questão da recuperação e removeu esse bloqueio; permanecem os gates independentes de reconciliação semântica e compatibilidade.
- Histórico: a matriz foi actualizada para 341 ficheiros locais e 273 entradas remotas (108 exactas, 120 mesmo nome/versão diferente, uma mesma versão/nome diferente, 112 local-only e 42 remote-only). Todas as linhas estão classificadas por identidade; a equivalência semântica dos grupos não exactos continua em revisão, e não foi executado repair.
- Segurança: 20 tabelas com RLS sem políticas continuam sem privilégios directos de cliente. O inventário remoto contém 141 funções SECURITY DEFINER; 83 são executáveis por authenticated (80 públicas e três privadas), nenhuma por anon, e todas têm search_path explícito. Isto é uma superfície de execução a rever por consumidor, não 83 avisos nem 83 vulnerabilidades. Não fazer revogação em bloco.
- `private.partner_access_grants`: a migration forward-only foi criada e integrada no CI; a RLS continua desactivada em produção até à aplicação autorizada. Sem privilégios directos de cliente.
- Auth: protecção contra palavras-passe comprometidas continua dependente da configuração/nível do plano e não é corrigível por migration SQL.
- Nenhuma migration, grant, policy, função ou dado de produção foi alterado; nenhum deploy foi efectuado.

**Este pacote é preparação e controlo de libertação. O bloqueio de recuperação foi removido por instrução expressa do proprietário em 21/12/2026. A aplicação das 20 migrations continua condicionada ao fecho dos gates independentes de reconciliação semântica, compatibilidade e preflight actualizado.**


## Revalidação read-only — 21/12/2026, após endurecimento do workflow

Foi repetida a consulta directamente ao projecto Supabase `zikjvjzbbfzrelbkaaci`, sem executar DDL, DML, alterações de grants, migrations ou alterações de dados.

**Estado do projecto e histórico**
- Projecto: `ACTIVE_HEALTHY`, PostgreSQL 17.6.1.
- Organização: plano `Free`.
- Cabeça do histórico: `20261219100203`; 273 registos de migrations.
- A cabeça coincide com o baseline documentado; não foi detectada deriva de versão nesta consulta.

**Confirmação objectiva de que a tranche ainda não está aplicada**
- `public.service_request_deliveries`: ausente.
- RPCs `admin_complete_service_request` e `respond_to_service_request`: ausentes.
- `public.partner_document_access_audit`: ausente.
- `public.advertising_admin_events`: ausente.
- Bucket `partner-payment-proofs` e metadados `proof_path`: ausentes.
- RPCs B6 `begin_mpesa_credit_purchase`, `finish_mpesa_credit_purchase_initiation` e `reconcile_mpesa_credit_purchase`: ausentes.
- Guards de reconciliação de estornos e imutabilidade do ledger: ausentes.
- `private.partner_access_grants`: RLS continua desactivado.
- `service_role` mantém INSERT/UPDATE directo na carteira e UPDATE/DELETE no ledger, conforme baseline esperado antes da tranche.
- Não foram encontrados grupos duplicados de estornos nas categorias verificadas.

**Resultado:** o estado remoto continua coerente com a condição de migrations pendentes, e não com uma aplicação parcial detectável desta tranche. Isto não prova equivalência semântica integral das 273 migrations históricas nem substitui a execução integral do preflight SQL imediatamente antes de uma janela autorizada.

**CI na main**
- Commit `191a12578adcbeb6d8d380790ce07cbc4c9a5290`: CI concluído com sucesso; os 27 jobs foram executados, incluindo E2E multi-organização e testes isolados B6/B8-T05.
- Commit actual `2ed6128251d970b719ac6425e7bf379e9d2eebc4`: CI em execução na última consulta; não declarar aprovado até ao estado final.

**Registo da decisão de recuperação**
- O proprietário confirmou em 21/12/2026 que a questão da recuperação foi resolvida e instruiu a remoção deste bloqueio do processo de libertação.
- Não foi encontrada, nas ferramentas disponíveis, uma operação que permita comprovar um restauro de um ponto anterior à tranche. Não se deve confundir a capacidade de restaurar o projecto com evidência de que existe um ponto de recuperação adequado.
- A decisão do proprietário é tratada como resolução deste gate; não reabrir este bloqueio sem informação nova que contradiga a decisão.

**Decisão operacional**
- Não aplicar as 20 migrations, não reparar o histórico e não publicar o código actual em produção enquanto a compatibilidade e a recuperação não forem demonstradas.
- Continuar desenvolvimento e validação na `main` com PostgreSQL isolado em CI, sem branches pagas.

## 7. Reconciliação semântica global — resultado da execução de 21/12/2026

### Evidência executada

- CI do commit `cf801b667970f2020eb49334d93e09b81832a409`: **27/27 jobs concluídos com sucesso** (run `50853591794`).
- A cobertura de CI inclui os 20 ficheiros de migration da sequência e cenários isolados para B8-T05, B6, ledger, comprovativos, ciclo M-Pesa, RLS e isolamento multi-organização.
- Consulta read-only ao catálogo de produção confirmou a ausência dos objectos-alvo e a presença das permissões antigas descritas no preflight integrado.
- Não foram executadas migrations, reparações do ledger, alterações de grants, DDL, DML, deploys ou operações de restauro.

### Reconciliação por proveniência e efeito — limite ainda aberto

A reconciliação disponível cobre o inventário completo de identidade (342 ficheiros locais, 273 entradas remotas) e prova directa de efeitos para os blocos prioritários. Contudo, **não é correcto declarar a reconciliação semântica integral fechada**:

1. Existem 42 entradas remotas sem SQL-fonte no repositório. O ledger remoto guarda versão/nome, não o corpo SQL nem checksum.
2. Existem 120 pares com o mesmo nome e versões diferentes. A identidade não prova que os corpos SQL sejam iguais.
3. Existem 92 migrations locais sem correspondência directa de versão/nome cujo efeito ainda não tem prova individual suficiente.
4. A presença de objectos actuais não prova, por si só, que uma migration histórica específica foi aplicada: o efeito pode ter sido consolidado, alterado ou substituído por migrations posteriores.

Classificação final por lote:
- **Equivalência/efeito confirmado:** apenas onde há comparação directa de função, trigger, policy, grant, coluna ou constraint e respectivo contrato.
- **Consolidado/supersedido/parcial:** não reaplicar; requer validação do contrato actual e dos consumidores.
- **Pendente confirmado:** B8-T05 (6) + B6 (13) + RLS forward-only (1), total 20.
- **Não resolvido por falta de fonte/evidência:** as 42 entradas remote-only, os 120 pares de versão divergente e as 92 migrations locais sem prova individual.

Não foi possível obter do ledger remoto o SQL original das 42 entradas nem demonstrar checksum histórico para as correspondências exactas. Esta limitação não pode ser resolvida com `migration repair`, replay ou inferência por nome.

### Gate de compatibilidade e preflight

O preflight integrado `scripts/ops/assert-integrated-release-preflight.sql` é o único gate de escrita aplicável à tranche actual. Confirma cabeça remota exacta, ausência das 20 versões-alvo, dependências B8-T05/B6, estado esperado de RLS/grants, ausência de estornos duplicados e âncoras SQL das funções reescritas. Deve ser executado novamente, sem alterações, imediatamente antes de qualquer janela futura.

Os preflights históricos isolados de B8 não substituem este gate integrado: alguns foram escritos para uma cabeça anterior e não devem ser usados como autorização autónoma para a tranche actual.

**Resultado actual dos gates:**
- CI isolado: aprovado.
- Compatibilidade estrutural de base e objectos pendentes: confirmada por consulta read-only.
- Preflight integrado: condições principais verificadas individualmente nesta revisão; execução formal do ficheiro completo contra produção continua por fazer.
- Reconciliação semântica histórica integral: **aberta**.
- Recuperação anterior à tranche: **resolvida por confirmação expressa do proprietário em 21/12/2026**; já não constitui bloqueio activo.

### Sequência final — não executar enquanto os gates estiverem reprovados

1. Recuperar fontes SQL das 42 entradas remotas de um artefacto de release fiável e completar a comparação das migrations divergentes.
2. Manter registada a resolução do gate de recuperação declarada pelo proprietário; prosseguir com a reconciliação semântica, a compatibilidade Edge e o preflight actualizado.
3. Congelar alterações concorrentes e recolher novamente o ledger e o SHA exacto da aplicação.
4. Executar o preflight integrado completo, rever o resultado e preservar o artefacto.
5. Aplicar individualmente as seis migrations B8-T05, depois as treze B6 e por fim a migration RLS forward-only, parando à primeira falha.
6. Executar os postflights B8-T05 e B6, os smoke tests autenticados e o teste de isolamento multi-organização.
7. Publicar Edge Function(s) necessárias e aplicação Vercel apenas após compatibilidade confirmada, com autorização explícita de produção e verificação pós-deploy.
8. Arquivar SHA, CI, ledger antes/depois, outputs dos pre/postflights, logs e evidência de recuperação.

**Recuperação:** o proprietário declarou resolvida a questão da via de recuperação e ordenou a remoção do bloqueio em 21/12/2026. **Sem branches pagas:** todo o desenvolvimento e CI continuam em `main` e em PostgreSQL isolado gratuito. Nenhuma branch paga ou ambiente Supabase pago será criado.

## 8. Execução E2E complementar — 21/12/2026

### 8.1 Recuperação de fontes históricas

Foram verificadas a branch principal, a lista de releases GitHub e os artefactos de Actions (zero artefactos disponíveis). Foi também feita pesquisa de código por cinco identificadores representativos das entradas remote-only; não foram encontrados ficheiros SQL. As 42 entradas permanecem individualizadas no inventário CSV, agora classificadas como não recuperadas na branch principal nem nos artefactos/release disponíveis. Isto **não** prova inexistência em backups externos, cópias locais ou históricos privados não acessíveis; não inventar nem reconstruir SQL por nome.

### 8.2 Efeitos observados em produção

Consulta read-only executada após o preflight:
- migration head: `20261219100203`;
- migrations-alvo aplicadas: `0/20`;
- `service_request_deliveries`: ausente;
- RPC `respond_to_service_request(uuid,text)`: ausente;
- RPC `begin_mpesa_credit_purchase(uuid,text,text)`: ausente;
- `partner_ad_payment_orders` e `private.partner_access_grants`: presentes;
- RLS em `private.partner_access_grants`: desactivado, conforme baseline do gate;
- bucket `partner-payment-proofs`: ausente;
- grupos duplicados de estornos nas categorias verificadas: `0`.

Os resultados confirmam que a tranche de 20 migrations continua por aplicar e que as condições observadas correspondem ao baseline esperado pelo preflight. Não provam equivalência semântica de todo o histórico.

### 8.3 Preflight formal

O bloco `DO $release_preflight$` do ficheiro `scripts/ops/assert-integrated-release-preflight.sql` foi executado directamente via SQL read-only no projecto de produção e terminou sem erro SQL. A consulta read-only subsequente confirmou os valores listados em 8.2. Não foram executados DDL, DML, grants, migration repair ou operações de escrita.

O preflight deve ser repetido imediatamente antes de qualquer janela de libertação, porque o estado pode mudar. O resultado actual não é autorização para aplicar migrations.

### 8.4 CI e testes integrados

Run `50854330398`, commit `2ee52657256e1277bfe4ac11db4e94a2399227fd`: **27/27 jobs concluídos com sucesso**. Inclui `service-request-t05-e2e`, `credit-ledger-integrity`, `partner-read-rpcs-tenant-isolation`, `private-media-storage-http-e2e`, `credit-purchase-settlement-e2e`, `partner-payment-proof-storage`, `partner-mpesa-lifecycle` e `partner-refund-guards`. Esta é evidência de testes em ambientes isolados, não de execução pós-migration em produção.

### 8.5 Compatibilidade das Edge Functions

Estado publicado observado no Supabase:
- `mpesa-c2b-callback`: ACTIVE, versão 1, `verify_jwt=false`. A fonte publicada não contém o ramo de correlação para `credit_purchase_requests), enquanto a fonte da `main` já o contém. **Drift confirmado**.
- `mpesa-sandbox-test`: ACTIVE, versão 11, `verify_jwt=true). O conteúdo publicado não é idêntico ao ficheiro actual da `main); requer revisão diferencial antes de qualquer substituição.
- `mpesa-credit-purchase`: existe na `main`, mas não consta da lista de Edge Functions publicadas. Depende dos RPCs B6 ainda ausentes em produção.

Decisão: não publicar nenhuma destas funções nesta etapa. A publicação de `mpesa-credit-purchase` antes das migrations criaria incompatibilidade funcional; substituir o callback antes de validar o conjunto B6 poderia deixar um caminho de callback parcialmente activo. O callback actual não liquida pagamentos directamente; a fonte local encaminha callbacks de créditos para o ledger de callbacks e a liquidação permanece dependente de reconciliação autenticada.

### 8.6 Decisão E2E de libertação

- Testes automatizados e preflight read-only: aprovados no estado observado.
- Compatibilidade Edge Functions: **não fechada**; drift e função ausente documentados.
- Reconciliação histórica integral: **não fechada**; 42 fontes remote-only não recuperadas, além dos outros grupos divergentes já identificados.
- Recuperação anterior à tranche: **declarada resolvida pelo proprietário em 21/12/2026**; removida como bloqueio activo.
- Aplicação das 20 migrations e deploy: **bloqueados**.

Próxima execução técnica: fechar a reconciliação individual dos 42 registos com evidência alternativa de efeitos/contratos, rever o diff exacto das duas Edge Functions publicadas versus `main`, e preparar um pacote de compatibilidade para publicação coordenada após a tranche B6. Não criar branches pagas nem ambientes pagos.


### 8.7 Diferencial exacto das Edge Functions — reconsulta de 21/12/2026

A fonte publicada foi recuperada directamente do projecto Supabase e comparada com os ficheiros da branch `main`:

- **`mpesa-c2b-callback` — versão publicada 1, `verify_jwt=false`:** o código publicado apenas procura `financial_payments` e encaminha callbacks correspondentes para `record_mpesa_gateway_callback`. A versão da `main` acrescenta a procura de `credit_purchase_requests`, valida o estado `PAYMENT_PENDING`, os estados de tentativa `ACCEPTED/UNKNOWN/REQUESTING` e a correspondência do conversation ID antes de chamar a mesma RPC. Logo, a publicação actual não suporta o novo ramo de callbacks de compra de créditos. O callback não deve ser substituído até as migrations B6 e o contrato RPC estarem aplicados e validados.
- **`mpesa-sandbox-test` — versão publicada 11, `verify_jwt=true`:** a versão publicada usa parâmetros fixos de Sandbox (shortcode, MSISDN, valor e chave de teste) e configuração por variáveis de ambiente. A `main` usa a RPC `get_mpesa_gateway_runtime_config`, valida parâmetros dinâmicos e guarda/consulta a tentativa pelo `test_key` derivado da configuração. Não é uma simples actualização textual: altera a fonte de configuração e o contrato operacional. Não substituir sem teste de regressão autenticado e confirmação de que a RPC/configuração estão disponíveis.
- **`mpesa-credit-purchase`:** existe na `main`, mas não foi encontrada como função publicada. Depende das RPCs B6 de iniciação e reconciliação, ausentes no catálogo de produção na última verificação. Publicá-la agora causaria falhas de runtime.

**Acção técnica:** manter as versões publicadas sem alterações até a tranche de schema estar legitimamente pronta. Antes da publicação coordenada, executar verificação Deno/Edge no CI, testes de contrato das RPCs e smoke tests com autenticação; depois publicar callback, sandbox e credit-purchase na ordem documentada, validando cada versão e logs. Não usar chamadas reais de cobrança como teste de CI.

**CI da branch `main`:** o run `50855335348` no SHA `f5832003795d567bbaa25fb5c45cd5b47183970f` concluiu **27/27 jobs com sucesso**, incluindo `partner-read-rpcs-tenant-isolation`, `service-request-t05-e2e`, `credit-purchase-settlement-e2e`, `credit-ledger-integrity`, `partner-mpesa-lifecycle` e `partner-refund-guards`. O job `validate` também passou por instalação, auditoria, cobertura das 20 migrations, testes unitários, typecheck, lint e build. Esta aprovação é do SHA indicado; a alteração documental subsequente deve obter o seu próprio CI.


## 9. Registo operacional — execução parcial e desvio de histórico (21/12/2026)

### 9.1 CI

O commit `df48acd4bdeb7b5f318eb55c11797dd9b6889f23` concluiu o run `50857201583` com **28/28 jobs aprovados**. O job `validate` confirmou dependências, auditoria, cobertura isolada dos 20 ficheiros da tranche, testes unitários, typecheck, lint e build. O job `edge-function-typecheck` também passou para `mpesa-c2b-callback`, `mpesa-sandbox-test` e `mpesa-credit-purchase`.

### 9.2 Execução parcial confirmada em produção

Foram executados os seis ficheiros B8-T05, pela ordem prevista, com resposta de sucesso do mecanismo de aplicação. A verificação read-only posterior confirmou os seus efeitos funcionais:
- `respond_to_service_request(uuid,text)` presente;
- `admin_complete_service_request(uuid,text,text)` presente;
- `admin_update_service_request(uuid,text,numeric,text,timestamptz)` presente;
- `service_request_deliveries` presente;
- coluna `service_requests.quote_expires_at` presente;
- trigger `trg_capture_service_request_status_event_f372` presente.

**Desvio de rastreabilidade:** a ferramenta MCP `apply_migration` gera a versão remota com timestamp de execução; não aceita o timestamp original do ficheiro local. Em consequência, os seis registos foram criados como:

| Versão remota gerada | Nome |
|---|---|
| `20261221172649` | `b8_t05_requester_quote_decision` |
| `20261221172706` | `b8_t05_assignment_notifications` |
| `20261221172722` | `b8_t05_service_request_delivery` |
| `20261221172853` | `b8_t05_assignee_execution_start` |
| `20261221172910` | `b8_t05_service_request_safe_retries` |
| `20261221172925` | `b8_t05_service_quote_validity` |

Os seis SQL foram executados; contudo, as seis versões originais (`20261219100204` a `20261219150000`) não foram registadas. Não confundir sucesso de DDL com alinhamento do ledger.

### 9.3 Contenção e reconciliação obrigatória

- A sequência foi interrompida após as seis B8-T05. **Nenhuma das 14 migrations restantes B6/RLS foi aplicada.**
- Não foi executado qualquer `UPDATE`, `DELETE` ou edição manual em `supabase_migrations.schema_migrations`.
- Não remover os seis registos gerados por SQL directo.
- O preflight anterior, que esperava cabeça `20261219100203` e seis migrations B8-T05 ausentes, ficou obsoleto após esta execução; não o usar para autorizar nova escrita.
- Antes de prosseguir, obter output de `supabase migration list --remote` e reconciliar o ledger com o estado real. O procedimento suportado pelo Supabase para migrations cujo SQL já foi aplicado mas cuja versão local está ausente é `supabase migration repair --status applied <timestamp-original> --remote`; esta operação só corrige o histórico e não executa SQL. A operação inversa `--status reverted` remove um registo e não deve ser usada sem plano revisto e aprovação operacional.
- A reconciliação deve também resolver os seis registos com timestamps gerados, preservando a prova de que os respectivos SQL foram efectivamente executados. **Não executar repair por tentativa nem apagar registos para fazer o preflight antigo passar.**
- A ferramenta Supabase MCP disponível nesta sessão não expõe `migration repair`; não simular esta operação com SQL manual. A aplicação das restantes migrations deve aguardar uma sessão de CLI Supabase autenticada e o novo preflight desenhado para o estado parcial real.
- Manter Edge Functions sem publicação até o ledger e a tranche B6 estarem alinhados. Em particular, as RPCs `begin_mpesa_credit_purchase`, `finish_mpesa_credit_purchase_initiation` e `reconcile_mpesa_credit_purchase` continuam ausentes.
- Sem branches Supabase pagas ou ambientes de desenvolvimento pagos.

**Estado de produção após a contenção:** B8-T05 — 6 SQL executados e efeitos verificados, ledger desalinhado; B6 — 0/13; RLS forward-only — 0/1. Não declarar a tranche de 20 migrations aplicada nem libertação concluída.


## 10. Actualização de reconciliação — pesquisa em todas as branches (21/12/2026)

A pesquisa dos 42 ficheiros SQL remote-only foi alargada a **todas as 18 branches actualmente acessíveis no GitHub** (main + 17 branches adicionais). Os nomes exactos dos 42 ficheiros foram procurados na árvore Git de cada branch; resultado: **0/42 encontrados** fora do ledger remoto. Não foram encontrados em branches backup, closure, fix, integration, release, test ou UI. A matriz CSV foi actualizada com esta evidência.

Este resultado fecha a pesquisa nas branches acessíveis do repositório, mas não demonstra inexistência em clones locais, repositórios privados externos, arquivos de release não ligados ou backups. Os 42 SQL originais continuam sem fonte autoritativa e não podem ser reconstruídos por inferência.

### Estado remoto revalidado após a execução parcial

A listagem Supabase confirma a cabeça actual da sequência como seis registos adicionais com timestamps gerados entre `20261221172649` e `20261221172925`, mantendo os 273 registos anteriores. Os efeitos B8-T05 permanecem presentes:
- tabela `public.service_request_deliveries`;
- RPCs `respond_to_service_request` e `admin_complete_service_request`.

Os objectos B6 continuam ausentes:
- RPCs `begin_mpesa_credit_purchase`, `finish_mpesa_credit_purchase_initiation` e `reconcile_mpesa_credit_purchase`;
- bucket `partner-payment-proofs`.

A RLS de `private.partner_access_grants` permanece desactivada. Nenhuma das 14 migrations B6/RLS foi executada.

### Gate operacional que permanece

A única via segura para corrigir os seis registos é o comando oficial Supabase CLI `migration repair`, numa sessão autenticada que suporte a operação, com output preservado e validação posterior do ledger. A ligação MCP disponível nesta sessão não oferece esse comando e não permite executar a CLI sem criar um ambiente de execução adicional. Não usar SQL manual para editar `supabase_migrations.schema_migrations`, nem avançar com as 14 migrations B6 enquanto a sequência não estiver reconciliada.

**Sem branches pagas:** não foi criado qualquer branch Supabase, sandbox Vercel ou ambiente de execução pago para contornar esta limitação.


## 11. Procedimento operacional corrigido — ledger parcial e aplicação selectiva (21/12/2026)

### 11.1 Correcção do ledger B8-T05

A listagem read-only mais recente confirma 279 registos: 273 históricos + seis versões geradas pela ferramenta MCP. Os seis SQL B8-T05 já executados permanecem funcionalmente presentes. A correcção oficial deve ser feita com Supabase CLI autenticado, sem SQL manual:

1. Capturar `supabase migration list --remote=zikjvjzbbfzrelbkaaci` antes da alteração.
2. Marcar individualmente como `reverted` os seis timestamps gerados:
   - `20261221172649`
   - `20261221172706`
   - `20261221172722`
   - `20261221172853`
   - `20261221172910`
   - `20261221172925`
3. Marcar individualmente como `applied` os seis timestamps originais correspondentes:
   - `20261219100204`
   - `20261219110000`
   - `20261219120000`
   - `20261219130000`
   - `20261219140000`
   - `20261219150000`
4. Cada comando deve apontar explicitamente para `--remote=zikjvjzbbfzrelbkaaci`; manter confirmação interactiva (não usar `--yes` sem necessidade) e guardar o output de cada execução.
5. Repetir `supabase migration list --remote=zikjvjzbbfzrelbkaaci`. Aceitar a reparação apenas se os seis timestamps gerados desaparecerem, os seis originais aparecerem e a cabeça remota ficar em `20261219150000`.

Exemplo de sintaxe para cada versão, usando CLI v3 ou posterior:
```sh
supabase migration repair 20261221172649 --status reverted --remote=zikjvjzbbfzrelbkaaci
supabase migration repair 20261219100204 --status applied --remote=zikjvjzbbfzrelbkaaci
```
Repetir a forma para cada um dos doze timestamps listados. `migration repair` altera apenas o histórico, não executa nem desfaz SQL. Referência: documentação oficial Supabase CLI — migration repair.

### 11.2 Preflight pós-reparação

O ficheiro `scripts/ops/assert-integrated-release-preflight.sql` foi actualizado para o estado parcial real. Só deve ser executado **depois** da reparação acima. Espera:
- cabeça remota `20261219150000`;
- seis versões B8-T05 originais presentes e seis versões geradas ausentes;
- efeitos B8-T05 presentes;
- 14 versões B6/RLS ainda ausentes;
- dependências financeiras e funções-base presentes;
- zero grupos duplicados nos três tipos de estorno abrangidos;
- RLS de `private.partner_access_grants` ainda desactivada, como baseline da migration forward-only.

A consulta read-only de 21/12/2026 confirmou os efeitos B8-T05, as três famílias de RPC M-Pesa B6 ainda ausentes, o bucket `partner-payment-proofs` ausente, RLS ainda desactivada, zero grupos duplicados e os privilégios-base esperados. Os quatro anchors de reescrita B6.3/B6.4/B6.5-B6.6/B6.11 também coincidem com as definições actuais em produção.

### 11.3 Aplicação selectiva das 14 migrations B6/RLS

**Não executar `supabase migration up` nem `supabase db push` a partir da árvore completa da `main` sem filtragem.** O repositório contém 342 ficheiros locais e o histórico remoto não está semanticamente reconciliado por completo; a CLI pode considerar outros ficheiros locais pendentes além desta tranche.

Quando o ledger estiver reparado e o preflight passar, preparar um directório temporário de trabalho Supabase que contenha apenas:
- o `supabase/config.toml` validado;
- os 14 ficheiros de migration listados na secção 6.2 (B6.1–B6.13 + RLS forward-only), sem qualquer outro SQL.

Confirmar que a pasta temporária contém exactamente essas 14 migrations, e então usar a opção global `--workdir` do Supabase CLI para executar `migration list` e `migration up --remote=zikjvjzbbfzrelbkaaci` nesse directório. Não usar `--include-all` nem o directório completo da `main`. A execução deve parar à primeira falha; não saltar ficheiros nem marcar migrations como aplicadas manualmente. Capturar o output integral e verificar a lista remota depois de cada tranche.

A aplicação permanece condicionada ao preflight aprovado e à confirmação de que a pasta temporária contém somente as 14 migrations aprovadas. Os testes E2E em PostgreSQL isolado não substituem o preflight de produção.

### 11.4 Estado de execução desta actualização

- Produção: 6/20 SQL executados (B8-T05), efeitos verificados; ledger ainda não reparado.
- B6: 0/13 executadas.
- RLS forward-only: 0/1 executada.
- Preflight: script actualizado para o estado parcial, ainda não executado após reparação.
- CI do commit `27f538e0ed4061b25ac3fcdabc5720804bcd82dc`: 28/28 jobs concluídos com sucesso. Os commits posteriores de actualização do preflight ainda não têm run de CI confirmado.
- Edge Functions: nenhuma publicação efectuada.
- Sem branches ou ambientes pagos.


## 12. Execução complementar em produção — aplicação alternativa via Supabase MCP (21/12/2026)

**Esta secção substitui os estados anteriores de 0/14 e a condição de aguardar Supabase CLI para avançar com a execução SQL.** Por instrução expressa do proprietário, a indisponibilidade de um executor CLI gratuito deixa de ser condição de avanço. Foi utilizado o mecanismo alternativo oficial de aplicação de migrations disponibilizado pela ligação Supabase MCP, sem criar branches, sandboxes ou ambientes pagos.

### 12.1 Aplicação B6/RLS

As 14 migrations selectivas foram lidas da branch `main` do repositório `Alinvest-Lda/MozEmpresas` e aplicadas sequencialmente ao projecto `zikjvjzbbfzrelbkaaci`. Cada chamada de aplicação devolveu `success: true`; a sequência terminou sem falha:

| Ficheiro local | Versão registada pelo MCP |
|---|---|
| `20261221100000_guard_credit_purchase_manual_settlement.sql` | `20261221175540` |
| `20261221105000_b6_partner_bank_transfer_proof_upload.sql` | `20261221175623` |
| `20261221120000_b6_require_partner_bank_transfer_proof.sql` | `20261221175633` |
| `20261221130000_b6_clear_stale_partner_payment_proof.sql` | `20261221175716` |
| `20261221140000_b6_guard_partner_refund_reference_collision.sql` | `20261221175740` |
| `20261221150000_b6_reconcile_payment_before_partner_refund.sql` | `20261221175812` |
| `20261221160000_b6_partner_refund_ledger_idempotency.sql` | `20261221175844` |
| `20261221170000_b6_credit_refund_source_reconciliation.sql` | `20261221175931` |
| `20261221180000_b6_credit_ledger_append_only.sql` | `20261221175951` |
| `20261221190000_b6_wallet_balance_rpc_only.sql` | `20261221180003` |
| `20261221200000_b6_credit_purchase_payment_method_guard.sql` | `20261221180027` |
| `20261221210000_b6_mpesa_credit_purchase_end_to_end.sql` | `20261221180042` |
| `20261221220000_b6_partner_proof_single_upload_guard.sql` | `20261221180056` |
| `20261221230000_b8_private_partner_access_grants_rls_forward.sql` | `20261221180101` |

### 12.2 Verificação read-only pós-aplicação

A listagem remota apresenta agora 296 registos: 273 históricos anteriores + seis registos B8-T05 gerados + 14 registos B6/RLS gerados. A consulta de catálogo confirmou:

- Bucket `partner-payment-proofs` criado e privado.
- Colunas de comprovativo em `partner_ad_payment_orders), índice único do caminho e políticas Storage de upload/leitura presentes.
- Três índices de unicidade de estornos presentes.
- RPCs `begin_mpesa_credit_purchase`, `finish_mpesa_credit_purchase_initiation`, `reconcile_mpesa_credit_purchase` e `admin_list_mpesa_credit_gateway_callbacks` presentes.
- Coluna `credit_purchase_requests.mpesa_attempt_state` presente.
- RLS activa em `private.partner_access_grants`.
- Trigger de imutabilidade do ledger e trigger de reconciliação da origem de estornos presentes.
- `service_role` sem UPDATE/DELETE directo em `credit_transactions), nem UPDATE directo em `business_credit_wallets`.
- RPC de iniciação M-Pesa sem EXECUTE para `anon` ou `authenticated`, com EXECUTE para `service_role`; RPC de confirmação M-Pesa sem EXECUTE para `authenticated`.

Todas as verificações acima devolveram os valores esperados. Isto confirma a presença dos efeitos estruturais seleccionados; não substitui testes funcionais completos em produção nem autoriza publicação de Edge Functions.

### 12.3 Limite de rastreabilidade do ledger

O mecanismo MCP regista cada aplicação com timestamp de execução e não permite escolher o timestamp original do ficheiro. Por isso, as 14 versões locais não aparecem no ledger com os seus timestamps originais. Os seis registos B8-T05 anteriores também continuam com timestamps gerados. **Não foi executado `migration repair` nem SQL manual sobre `supabase_migrations.schema_migrations`.** Os 20 SQL da tranche foram executados e os efeitos B8-T05/B6/RLS foram verificados, mas o alinhamento do ledger com os nomes/timestamps originais permanece pendente como trabalho de rastreabilidade — não como condição para continuar o desenvolvimento funcional.

A listagem remota confirmou os 14 novos registos gerados acima e os seis registos B8-T05 já documentados na secção 9.2. Não se deve correr `migration up` sobre a árvore completa da `main` nem reaplicar estes SQL. Qualquer futura reconciliação do ledger deve preservar os registos e a evidência de execução, usando procedimento suportado, sem edição manual da tabela.

### 12.4 Estado operacional actualizado

- B8-T05: 6/6 SQL executados; efeitos estruturais confirmados.
- B6: 13/13 SQL executados; efeitos estruturais seleccionados confirmados.
- RLS forward-only: 1/1 executada; RLS confirmada activa.
- Total da tranche: **20/20 SQL executados**.
- Ledger: 20 registos com timestamps gerados pelo MCP; reconciliação dos timestamps originais pendente.
- Edge Functions: nenhuma publicação efectuada nesta execução.
- CI: não foi obtido novo resultado de CI para o SHA mais recente durante esta execução; não declarar CI actualizado aprovado.
- Sem branches pagas, sandboxes pagos ou ambientes de execução pagos.


## 13. Publicação coordenada e pós-flight — 21/12/2026

### 13.1 Edge Functions publicadas

Após a aplicação das 20 migrations, foram publicadas no projecto `zikjvjzbbfzrelbkaaci` as três funções da sequência M-Pesa, usando os ficheiros exactos da branch `main`:

| Edge Function | Versão activa | verify_jwt | Estado |
|---|---:|---:|---|
| `mpesa-c2b-callback` | 2 | false | ACTIVE |
| `mpesa-sandbox-test` | 12 | true | ACTIVE |
| `mpesa-credit-purchase` | 1 | true | ACTIVE |

A recuperação posterior de cada função publicada confirmou igualdade byte-a-byte do conteúdo `index.ts` com o ficheiro correspondente na `main`. Os hashes SHA-256 devolvidos pelo serviço foram registados na execução:
- callback: `5266018185b9de7b68c2ed0c08186f20b462884a5924025642249a08492219a7`
- sandbox: `b993d532db431cdeea25cd0d459f534babebe2a65aaf9f2c012861713ea31317`
- credit-purchase: `f5f08d4bf155596c1f4fbe92cd4612753863012bfdeb36ff5f5699046ea899c6`

A função callback mantém `verify_jwt=false` para receber notificações do gateway; o seu corpo valida os campos, correlaciona a referência e grava apenas a notificação de auditoria. Não liquida pagamentos com base no callback. As funções sandbox e credit-purchase exigem JWT; a primeira restringe o uso a super-admin activo e a segunda valida utilizador e papel de gestão da empresa. O checkout de créditos permanece explicitamente limitado ao ambiente Sandbox.

### 13.2 Pós-flight estrutural de produção

Foi executada consulta read-only ao catálogo PostgreSQL depois das publicações. **19/19 verificações estruturais passaram**, incluindo:
- seis RPCs de callback/configuração/reconciliação presentes;
- três RPCs de ciclo de compra de créditos presentes;
- bucket privado e colunas de comprovativo presentes;
- RLS activa em `private.partner_access_grants`;
- triggers de imutabilidade e protecção da origem de estorno presentes;
- escrita directa da `service_role` no ledger e carteira revogada;
- RPC de iniciação M-Pesa sem EXECUTE para `anon` e `authenticated`, mantendo EXECUTE para `service_role`.

A listagem Supabase confirmou as três funções como `ACTIVE` nas versões acima e a recuperação das fontes confirmou igualdade com `main`.

**Limite dos testes de runtime:** a ligação Supabase disponível não expõe um invocador HTTP de Edge Functions. Não foi executado um callback M-Pesa sintético nem uma chamada C2B real, e não foi feito pagamento de teste. A consulta aos logs não encontrou invocações destas três rotas depois da publicação. Assim, o estado ACTIVE e a igualdade de fontes estão confirmados; o smoke test HTTP autenticado/externo e o ciclo real Sandbox permanecem por executar com credenciais de utilizador e parâmetros de teste controlados. Não efectuar cobrança real como teste.

### 13.3 CI do registo documental

O commit desta secção deve ser validado pelo workflow `CI` da branch `main` (push). O resultado só será declarado aprovado depois de existir uma execução associada ao SHA exacto e todos os jobs terminarem com sucesso. A ausência de um executor Supabase CLI não é condição para este CI: o workflow usa runners GitHub-hosted e PostgreSQL isolado, sem branches Supabase pagas nem sandboxes Vercel.

### 13.4 Estado de fecho

- Migrations B8-T05/B6/RLS: 20/20 SQL executados; efeitos estruturais confirmados.
- Edge Functions: 3/3 publicadas e ACTIVE; conteúdo exacto igual à `main`.
- Pós-flight estrutural: 19/19 verificações aprovadas.
- Runtime HTTP e transacção Sandbox real: pendentes por ausência de invocador HTTP e de execução de pagamento autorizada nesta sessão.
- CI: pendente até confirmação do run no SHA desta secção.
- Vercel: sem novo deploy da aplicação web nesta etapa; a publicação solicitada aqui foi a das Edge Functions.


## 14. Consolidação final — 21/12/2026

### Estado confirmado na revisão final

- Branch principal: `main`, protegida; HEAD revisto: `8758ab2561aea6a5281e01eca715c6f673903e7d`.
- CI desse SHA: workflow `CI`, execução `50865294052`, concluída com sucesso (**28/28 jobs**).
- Produção Supabase: projecto `ACTIVE_HEALTHY`; as 20 migrations B8-T05/B6/RLS foram executadas e os efeitos estruturais seleccionados continuam confirmados.
- Edge Functions: `mpesa-c2b-callback` v2, `mpesa-sandbox-test` v12 e `mpesa-credit-purchase` v1 estão ACTIVE, com fontes iguais às da `main`.
- Pós-flight estrutural registado: **19/19 verificações aprovadas**.
- Runtime HTTP directo das Edge Functions: não executado nesta sessão; não existe invocador HTTP disponível na ligação. Não houve callback sintético, pagamento real ou transacção Sandbox. Esta limitação fica registada como teste operacional externo, não como motivo para bloquear a consolidação do restante projecto.
- Vercel: não foi feito novo deployment da aplicação web; o Git deployment continua desactivado no projecto.

### Revisão dos avisos Supabase

A consulta actual aos Security, Performance e Health Advisors terminou com cobertura completa dos três grupos. O snapshot apresenta avisos de configuração de protecção contra palavras-passe comprometidas, 84 funções SECURITY DEFINER executáveis por authenticated, 12 políticas RLS com reavaliação de funções por linha, 30 casos de políticas permissivas múltiplas, 21 tabelas com RLS sem políticas, 18 foreign keys sem índice de cobertura e 142 índices sem utilização registada.

Estes resultados são itens de revisão, não uma contagem de vulnerabilidades confirmadas. Em particular:
- Não fazer revogação em bloco das 84 funções SECURITY DEFINER. A revisão anterior confirmou search_path explícito nas funções analisadas; cada contrato de autorização deve ser avaliado pelo consumidor e pela função.
- As tabelas com RLS sem políticas exigem confirmar os grants efectivos e o acesso indirecto por funções privilegiadas; não criar políticas genéricas para silenciar o aviso.
- Os avisos de performance e índices não justificam alterações automáticas ou remoção de índices sem evidência de carga e dependências.
- A protecção contra palavras-passe comprometidas depende da configuração Auth disponível no projecto/plano e deve ser tratada como melhoria de configuração, não por migration SQL.

### Pull requests antigos e integração

As PRs #15 (`integration/transversal-e2e-closure`) e #11 (`closure/m1-b8`) continuam abertas e divergiram significativamente da `main`. Não foram integradas nem fechadas automaticamente: os respectivos diffs precisam de revisão selectiva contra o estado actual, porque a integração integral poderia reintroduzir versões antigas de código, migrations ou documentação. Nenhuma branch Supabase paga foi criada ou utilizada.

### Decisão de consolidação

1. Considerar concluída a consolidação estrutural da tranche B8-T05/B6/RLS e a publicação das três Edge Functions.
2. Manter a ressalva de rastreabilidade: os 20 registos de migration no ledger remoto foram gerados pelo mecanismo MCP e não correspondem aos timestamps originais dos ficheiros locais. Não executar repair ou SQL manual no ledger sem procedimento suportado e prova específica.
3. Manter o smoke test HTTP e a validação funcional Sandbox como testes operacionais externos pendentes; nunca substituir por pagamento real.
4. Tratar os avisos dos Advisors e as PRs divergentes como backlog de revisão selectiva, sem alterações em massa.
5. Não efectuar novo deploy, migration, alteração de grants/RLS ou transacção financeira como parte desta consolidação.
6. Continuar a trabalhar exclusivamente na `main`, sem branches pagas; qualquer alteração posterior deve ter CI aprovado no SHA exacto.

**Estado da fase:** consolidação documental e estrutural concluída; produção estruturalmente verificada; teste HTTP/runtime externo pendente e explicitamente delimitado.
