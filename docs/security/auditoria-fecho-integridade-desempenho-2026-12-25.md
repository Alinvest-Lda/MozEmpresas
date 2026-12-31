# Auditoria de fecho — segurança, integridade e desempenho
**Data:** 25 de Dezembro de 2026  
**Branch:** `main`  
**Projecto Supabase:** `zikjvjzbbfzrelbkaaci`

## 1. Resultado de CI
A execução anterior do CI foi cancelada pela chegada de commits posteriores enquanto jobs ainda estavam em curso. O job `validate` falhou porque recebeu vários jobs com resultado `cancelled`; não foi uma falha de teste funcional. Uma nova execução foi criada para o último commit da sequência, mas ainda não tinha resultado final no momento desta auditoria. Não declarar CI verde até ao fecho integral da execução.

A cobertura de migrações revista foi actualizada para 42 ficheiros. A verificação de cobertura exige que cada ficheiro exista, esteja chamado no workflow CI e que não existam versões duplicadas.

## 2. Autorização administrativa e Partner backoffice
- Foi adicionada cobertura negativa de RPCs administrativas para Intelligence Analyst sem permissões de gestão: alteração de papel de staff, criação de staff e alteração de conta Partner.
- Os testes verificam que as operações negadas não alteram memberships, dados institucionais ou o registo de auditoria de governação.
- O E2E de Partner cobre visibilidade de contas/documentos entre organizações, negação de escrita para perfil read-only, negação de visibilidade para perfil sem `partners.view` e bloqueio de caminho documental associado à conta errada.
- A execução inicial do job de governação falhou numa asserção de contagem de documentos: a fixture só garante um documento visível para a segunda organização, não dois. A asserção foi corrigida para reflectir a fixture real. O novo CI deve confirmar esta correcção.

## 3. Imutabilidade financeira e trilhos de auditoria
Foi aplicada a migração `financial_and_audit_append_only_service_role_hardening`:
- Retirados privilégios directos de UPDATE, DELETE e TRUNCATE do `service_role` em logs de auditoria e histórico de alterações seleccionados.
- `credit_wallet_adjustment_events` passou a ter trigger de imutabilidade para UPDATE/DELETE.
- O CI de integridade do ledger foi alargado para verificar trigger e privilégios, além dos controlos existentes de `credit_transactions`, idempotência de reembolsos e wallet RPC-only.

Verificação directa posterior confirmou ausência de privilégios UPDATE/DELETE/TRUNCATE do `service_role` e presença dos triggers de imutabilidade nas oito tabelas revistas: account admin audit, business admin audit, credit wallet adjustment events, financial audit action history, Partner documents, Partner operational audit, Partner relationship audit e platform staff audit.

## 4. RLS e políticas permissivas
- Foi criada leitura institucional de `partner_accounts` via `partners.view`.
- Foram consolidadas políticas redundantes de leitura/gestão para documentos e auditorias Partner.
- Foram removidas políticas de leitura do portal externo descontinuado em campanhas, alvos, benefícios, ajustes de pagamento, eventos de estado e ordens de pagamento. A leitura de backoffice foi atribuída a `partners.view`.
- A contagem do Supabase Performance Advisor para múltiplas políticas permissivas passou de 41 para 37.
- Permanecem 22 tabelas com RLS sem políticas. As verificações anteriores mostraram ausência de grants directos para `anon` e `authenticated` nas tabelas públicas analisadas; este padrão é deny-by-default e não deve ser corrigido com políticas genéricas.
- Permanecem 82 funções `SECURITY DEFINER` executáveis por utilizadores autenticados. A revisão directa das funções administrativas `admin_*` não encontrou funções sem qualquer padrão de verificação de identidade/permissão. A lista completa ainda requer análise funcional individual; não revogar EXECUTE em massa.
- Protecção contra passwords comprometidas continua desactivada no Auth e requer decisão/configuração de plano.

## 5. Índices e desempenho
- Aplicados 16 índices para chaves estrangeiras públicas sem cobertura, com fixture e job CI isolados.
- A verificação directa confirmou os 16 índices.
- O Performance Advisor passou a reportar 3 FKs sem índice: duas em tabelas privadas de configuração/auditoria M-Pesa e uma em tabela de testes M-Pesa. Estas ficaram fora desta intervenção por estarem fora do escopo activo definido para esta sequência.
- O número de índices não utilizados passou de 143 para 159 após a criação dos 16 novos índices; é esperado em índices recém-criados e em tabelas de baixo volume. Não foram removidos índices com base apenas nesse aviso.
- As estatísticas de tabelas pequenas/sem volume são insuficientes para justificar remoções. É necessária observação com carga real antes de qualquer poda.

## 6. Verificações operacionais
- Memberships externas activas de Partner: 0.
- Convites externos pendentes: 0.
- Contas institucionais Partner preservadas: 1.
- Migrações recentes aplicadas e registadas no Supabase: leitura Partner, hardening de auditoria/ledger, consolidação RLS, cobertura de FKs e retirada de políticas do portal externo.
- Não houve publicação em produção, alteração de bypass de `main`, nem mudança de branches.

## 7. Pendências de fecho
1. Obter CI integralmente concluído e corrigir qualquer falha real do novo job de governação, ledger ou cobertura de índices.
2. Executar testes negativos adicionais nas RPCs de aprovação financeira/contratual e nas RPCs de exclusividade, cobrindo perfis sem permissões específicas.
3. Completar testes de imutabilidade para os trilhos de auditoria com sessão `service_role` e validar os caminhos de inserção legítimos via RPC.
4. Reavaliar as 37 combinações de políticas permissivas remanescentes por semântica; não são automaticamente vulnerabilidades.
5. Reavaliar os índices não utilizados após tráfego representativo.
6. Verificar a configuração de protecção contra passwords comprometidas no plano disponível.
7. Auditoria final de produção, smoke tests e monitorização após autorização de publicação.
8. Rever o bypass permanente de `main` apenas na etapa de encerramento.

## 8. Estado de conclusão
A baseline histórica de 89% não foi recalculada. Esta auditoria não atribui uma nova percentagem global porque a execução integral do CI e os testes finais acima continuam pendentes. O estado correcto é **fecho técnico em validação**, não projecto concluído.

## Actualização — 25/12/2026 (reforço append-only)

Foi aplicada a migração `20261225150000_harden_remaining_audit_append_only_grants.sql` ao projecto Supabase activo e registada em `main`.

- Revogados UPDATE, DELETE e TRUNCATE de `service_role` em `partner_relationship_action_history` e `access_audit_log`.
- Criada trigger BEFORE UPDATE OR DELETE em `access_audit_log`, com erro `ACCESS_AUDIT_LOG_IMMUTABLE`.
- Verificação directa posterior: os oito alvos financeiros/auditoria consultados apresentam UPDATE/DELETE/TRUNCATE indisponíveis a `service_role`; os oito têm pelo menos um trigger activo.
- INSERT e SELECT foram preservados.

O CI disparado por este commit encontra-se pendente; não declarar aprovação até conclusão de todos os jobs. O último FK sem índice público não foi alterado nesta tranche porque ainda requer identificação de uso/consulta e avaliação de impacto.


## Actualização final de validação — 25/12/2026

### CI integral
A execução **#4610** (commit `3b59cec1525a22f43f33911d0d55f9777b9d7301`) terminou com **29/29 jobs aprovados**, sem falhas. O job agregador `validate` confirmou instalação de dependências, auditoria de dependências, cobertura das 38 migrações revistas, testes unitários, type check, lint e build de produção. O E2E `platform-staff-governance-e2e` e o job `credit-ledger-integrity` também terminaram com sucesso.

### Recontagem directa de RLS e políticas
- A recontagem directa no catálogo PostgreSQL confirmou **17 tabelas públicas com RLS activo e sem políticas**. A verificação de privilégios feita anteriormente confirmou que estas tabelas não concedem SELECT/INSERT/UPDATE/DELETE directamente a `anon` nem a `authenticated`; mantêm-se deny-by-default.
- A consulta directa agrupada por tabela, conjunto de papéis e comando identificou **14 grupos** com mais de uma política permissiva. Este indicador SQL não é equivalente à contagem do Performance Advisor (37 reportada na leitura anterior); não se devem misturar as métricas nem eliminar políticas sem revisão semântica.

### Índices e escopo
A última verificação directa de cobertura de FK no schema público identificou como única FK sem índice a coluna `user_id` de `mpesa_sandbox_test_runs`. Mantém-se fora do escopo prioritário por directiva. O job `public-fk-index-coverage` passou e verificou os 16 índices cobertos pela fixture CI.

### Estado corrigido
As declarações anteriores neste documento de CI pendente/cancelado e de 22 tabelas RLS sem políticas são históricas e ficam substituídas por esta actualização: **CI #4610 aprovado (29/29)** e **17 tabelas** na recontagem actual. Os oito alvos financeiros/auditoria continuam verificados com UPDATE/DELETE/TRUNCATE revogados para `service_role` e triggers activos, conforme a validação directa já registada.

A baseline histórica de fecho global continua em 89% e não foi recalculada. CI verde valida a versão e os testes automatizados, mas não equivale a autorização para publicação nem encerra as verificações operacionais de produção. Não foi feito deploy, não foi alterado o bypass de `main` e o trabalho permanece exclusivamente nessa branch.


## Actualização de fecho — 27/12/2026

### CI e governação administrativa
- A execução CI **#4617** terminou com **29/29 jobs aprovados**, incluindo `platform-staff-governance-e2e`, `credit-ledger-integrity` e `public-fk-index-coverage`.
- Commit validado: `983cd73f09a816bf8ab37fa355c34885d7716d3b`.
- O E2E cobre tentativas de um Partnerships Manager executar confirmação de transferência bancária, emissão de factura, registo de transferência e cancelamento de campanha. As quatro operações foram rejeitadas com `FORBIDDEN`; o teste confirma ausência de alterações nos registos financeiros e no trilho de auditoria.
- O teste de transição de campanha não faz parte deste fixture isolado e não é declarado coberto por esta execução.

### Releitura dos Supabase Advisors e das políticas
- A leitura actual do Security Advisor continua a reportar 82 funções `SECURITY DEFINER` executáveis por `authenticated`. Isto é um alerta de superfície de execução, não prova isolada de vulnerabilidade: não se deve revogar EXECUTE em massa. Mantém-se necessária revisão funcional por grupos de RPC, identidade, permissões internas e `search_path`.
- O alerta de protecção contra passwords comprometidas permanece activo e depende da configuração/plano Supabase disponível.
- O Performance Advisor reporta 37 combinações com múltiplas políticas permissivas. A consulta directa anterior agrupou 14 combinações; são métricas diferentes. A revisão directa das políticas de `financial_documents` e `financial_payments` confirmou sobreposição entre políticas de leitura e políticas de backoffice. Não foram removidas políticas automaticamente: a alteração exige preservar os âmbitos de negócio, Partner e backoffice e repetir os E2E.
- O Advisor reporta três FKs sem índice, todas em estruturas M-Pesa (duas privadas e uma tabela de testes pública). Permanecem fora da prioridade activa definida pelo utilizador.
- O Health Advisor não reportou issues na leitura actual.
- A leitura de grants confirma privilégios SQL de DML para `authenticated` em `financial_documents` e `financial_payments`; a autorização efectiva continua dependente das políticas RLS. Não foi feita alteração de grants ou políticas nesta revisão.

### Estado
- CI automatizado: **aprovado (29/29)**.
- Revisão dos alertas RLS/Advisor: **parcialmente concluída; sem alterações destrutivas**.
- Auditoria funcional individual das 82 RPC SECURITY DEFINER, testes negativos adicionais para aprovação financeira/contratual e exclusividade, e smoke tests de produção: **pendentes**.
- A baseline histórica de fecho global mantém-se em **89%**, sem recálculo. O CI aprovado não autoriza publicação.
- Sem deploy, sem alteração do bypass de `main`; trabalho mantido exclusivamente na branch `main`.


## Actualização de fecho — confirmação CI #4618 (27/12/2026)

A execução **#4618** terminou com **29/29 jobs concluídos com sucesso**, incluindo o agregador `validate`. Evidência: [GitHub Actions — execução #4618](https://github.com/Alinvest-Lda/MozEmpresas/actions/runs/52075612257).

A execução confirmou os seguintes blocos automatizados:
- `migration-hardening`: migrações e hardening de funções SECURITY DEFINER;
- `platform-staff-governance-e2e`: governação e limites de permissões administrativas;
- `credit-ledger-integrity`: integridade do ledger e controlos financeiros;
- `partner-document-access-audit`: privilégios, inserção legítima e imutabilidade do trilho de acesso documental;
- `partner-refund-guards`: validações de prova de pagamento, referências e reconciliação;
- `public-fk-index-coverage`: cobertura dos índices de chaves estrangeiras;
- `owner-opportunity-lifecycle`, `owner-listing-lifecycle`, `advertising-bank-transfer-lifecycle` e restantes E2E de ciclo de vida;
- `validate`: dependências, auditoria de dependências, cobertura de migrações, testes unitários, type check, lint e build.

### Fecho das frentes avançadas

Com a execução integral aprovada, ficam concluídas, no âmbito da validação automatizada actual:
1. CI, build e validação automatizada;
2. cobertura de migrações incluídas no workflow;
3. testes existentes de governação administrativa e isolamento Partner;
4. testes automatizados existentes de integridade do ledger e protecção contra reembolsos inconsistentes;
5. teste de auditoria documental com sessão `service_role`, inserção legítima e rejeição de UPDATE/DELETE;
6. verificação CI dos 16 índices de FK abrangidos pela fixture.

Esta conclusão não estende a cobertura a RPCs não incluídas nos fixtures, não substitui a revisão semântica das políticas RLS e não declara concluída a revisão individual das 82 funções SECURITY DEFINER. Os alertas de múltiplas políticas permissivas continuam a exigir análise por âmbito funcional.

### Estado actualizado

- CI #4618: **29/29 — aprovado**.
- Frentes avançadas com evidência automatizada: **concluídas para o escopo coberto pelos respectivos jobs**.
- Revisão funcional RLS/SECURITY DEFINER, testes negativos adicionais de aprovação financeira/contratual e exclusividade, e validação operacional em produção: **continuam pendentes**.
- Baseline histórica global de 89%: mantida até recálculo integral da checklist; não é elevada automaticamente com base no CI.
- Sem deploy, sem publicação e sem alteração do bypass permanente de `main`.


## Actualização — revisão SECURITY DEFINER (27/12/2026)

### Inventário directo do catálogo PostgreSQL
A recontagem foi feita directamente no projecto Supabase activo, limitada aos schemas de aplicação `public` e `private`:

- 145 funções/procedures SECURITY DEFINER inventariadas: 140 em `public` e 5 em `private`.
- 82 funções em `public` têm EXECUTE efectivo para `authenticated`, coincidindo com as 82 reportadas pelo Security Advisor.
- Existem ainda 3 funções no schema `private` com EXECUTE efectivo para `authenticated`; não são endpoints RPC expostos pelo schema público.
- No total, 85 funções/procedures dos dois schemas têm EXECUTE efectivo para `authenticated`; 0 têm EXECUTE efectivo para `anon`.
- As 85 funções executáveis por `authenticated` têm `search_path` configurado e incluem referência ao contexto de identidade `auth.uid()` ou `auth.jwt()`. Esta verificação é estática e não prova, isoladamente, autorização correcta em cada ramo.
- Não foi encontrado SQL dinâmico nas funções autenticadas amostradas nesta passagem.
- A contagem do Security Advisor (82) corresponde exactamente às funções expostas em `public`; a contagem total de catálogo (85) inclui as 3 funções internas de `private`.
- Os schemas `public` e `private` não foram alterados em permissões nesta intervenção.

### Revisão funcional por amostra
Foram lidos os corpos completos de helpers de autorização, operações Partner, métricas empresariais, rede profissional, suporte e decisões de pedidos. Nos casos revistos, os limites observados são baseados em identidade autenticada e contexto próprio: proprietário/membro de empresa, membro da conta Partner, participante de ligação profissional, requerente do pedido ou titular do ticket. As RPCs administrativas consultadas usam verificações de papel/permissão ou delegam em helpers de autorização. A amostra não substitui a revisão funcional integral das 85 funções executáveis.

### Correcção aplicada
Foi identificado um helper autenticado com `SECURITY DEFINER`, `public.has_platform_permission(text)`, cujo `search_path` estava definido como `public, auth` sem colocar explicitamente `pg_temp` no fim. O corpo já usa referências qualificadas para tabelas e `auth.uid()`, mas o caminho foi normalizado para defesa em profundidade:

- Migração: `20261227100000_harden_platform_permission_search_path.sql`.
- Configuração aplicada: `search_path=public, auth, pg_temp`.
- Verificação directa pós-aplicação: configuração confirmada; EXECUTE continua permitido a `authenticated` e negado a `anon`.
- CI #4621 inclui fixture isolada que aplica a migração e verifica a configuração. A execução estava pendente no momento desta actualização.

### Estado desta frente
O inventário e a revisão estática inicial foram actualizados, e a única anomalia de `search_path` identificada numa função exposta a `authenticated` foi corrigida e verificada no projecto. Permanecem por concluir a revisão funcional individual das restantes RPCs, a verificação negativa de cada família de autorização e a confirmação CI #4621. Não foram revogados privilégios em massa nem alteradas funções sem evidência de risco.


## Actualização — reforço de testes SECURITY DEFINER e governação administrativa (27/12/2026)

### Correcção do teste de migração
A execução CI #4624 revelou erro de quoting SQL no fixture da função `has_platform_permission`, não uma falha da função aplicada em produção. O fixture foi corrigido para usar delimitadores dollar-quoted válidos. Commit: [7afe0ea](https://github.com/Alinvest-Lda/MozEmpresas/commit/7afe0eaaa07d31f2b197cb2c5e47d5875b2a68f9).

### Cobertura adicional das RPCs de governação
O teste `scripts/ci/verify-platform-staff-governance.sql` passou a verificar, para as quatro RPCs de governação de pessoal:
- existência da assinatura;
- EXECUTE concedido a `authenticated` e negado a `anon`;
- propriedade `SECURITY DEFINER`;
- `search_path` explícito e terminado em `pg_temp`.

A fixture mantém os testes E2E existentes de superadministrador, utilizador comum e analista sem privilégios, incluindo tentativas de alteração de funções, onboarding indevido, verificação de ausência de efeitos laterais, auditoria e revogação de sessões. Commits: [76eb324](https://github.com/Alinvest-Lda/MozEmpresas/commit/76eb324fb5a2a287a6c9adb40e8e1eecca524256) e [d2087bc](https://github.com/Alinvest-Lda/MozEmpresas/commit/d2087bc14339516ecefc62c24a2583353ae26132).

### Confirmação directa em produção
A consulta ao catálogo Supabase confirmou novamente:
- `has_platform_permission(text)`: `search_path=public, auth, pg_temp`;
- as quatro RPCs de governação: `search_path=pg_catalog, public, auth, pg_temp`;
- EXECUTE para `authenticated` e ausência de EXECUTE para `anon` em todas as cinco funções.

### Estado CI e limitações
A execução CI #4627, associada ao commit mais recente, estava pendente e ainda sem jobs publicados no momento da consulta: [GitHub Actions — execução #4627](https://github.com/Alinvest-Lda/MozEmpresas/actions/runs/52082935091). Não se declara aprovação até conclusão dos jobs. A revisão individual das 85 funções autenticadas continua em aberto; o inventário estático e a amostra não equivalem a cobertura semântica integral.


### Actualização de triagem e correcção do CI (27/12/2026)

A execução CI #4628 confirmou que a falha estava no fixture da etapa `migration-hardening`: a definição de teste de `has_platform_permission` ainda continha um delimitador dollar-quoted inválido (`as $ select true $;`). O teste foi corrigido para `as $$ select true $$;` no commit [6d5ee40](https://github.com/Alinvest-Lda/MozEmpresas/commit/6d5ee400cce1b9213520694e17bbd73ed5a7460f). A nova execução CI #4630 foi iniciada; aguarda-se o resultado.

A triagem do catálogo também distinguiu os três SECURITY DEFINER autenticados no schema privado:
- `private.is_commerce_order_buyer_user(uuid)` tem `search_path=pg_catalog, public, auth, pg_temp`;
- `private.user_administered_business_ids()` e `private.user_managed_business_ids()` usam `search_path=''`, com referências a tabelas e identidade qualificadas. O caminho vazio é uma configuração deliberadamente restritiva, não uma ausência de hardening.
- Nenhuma das três funções privadas é executável por `anon`.

Assim, as 82 funções públicas autenticadas têm `search_path` explícito com `pg_temp`; as três privadas também têm configuração explícita, sendo duas com caminho vazio. A análise estática não encontrou referências a `user_metadata` nem SQL dinâmico nas 85 funções. Esta verificação é um filtro de risco, não uma prova de autorização funcional: continua necessária a revisão semântica por família de RPC e dos fluxos negativos correspondentes.


### Correcção do fluxo imutável de ajustes de carteira (27/12/2026)

A revisão semântica da RPC `admin_adjust_credit_wallet(uuid,integer,text,uuid)` identificou incompatibilidade com o trigger append-only de `credit_wallet_adjustment_events`: a função inseria o evento, criava a transacção do ledger e tentava actualizar o evento para preencher `transaction_id`. O trigger `credit_wallet_adjustment_events_immutable` rejeita qualquer UPDATE, pelo que o fluxo falhava integralmente.

A migração `20261227120000_fix_credit_wallet_adjustment_immutable_event_flow.sql` corrige a sequência sem enfraquecer a imutabilidade: gera previamente o ID do evento, insere a transacção do ledger com esse ID como referência, insere o evento já com `transaction_id` preenchido e só então actualiza o saldo da carteira. Todas as operações permanecem na mesma transacção; a chave de idempotência e o bloqueio advisory são mantidos. A migração foi aplicada ao projecto Supabase.

A correcção não altera grants, não remove triggers de imutabilidade e não permite UPDATE/DELETE do evento. A cobertura CI específica de execução da nova migração ainda deve ser acrescentada/confirmada antes de considerar este subfluxo fechado. A revisão semântica das restantes famílias SECURITY DEFINER continua em curso.


### Validação de atribuição na auditoria financeira (27/12/2026)

A revisão da RPC `admin_update_financial_audit_issue_f329` encontrou dois pontos de validação insuficiente: a ausência de rejeição explícita de `p_status IS NULL` e a possibilidade de atribuir uma ocorrência a um UUID que não correspondesse a membro activo da equipa da plataforma. A função já exigia Super Admin activo e confirmava que a ocorrência fazia parte da auditoria financeira actual.

A migração `20261227123000_validate_financial_audit_assignee.sql` acrescenta validação explícita da chave e do estado, rejeita atribuições para utilizadores sem vínculo activo em `platform_members`, mantém o controlo Super Admin e conserva a verificação de ocorrência na auditoria actual. Foi aplicada ao projecto Supabase. A função mantém EXECUTE para authenticated e não concede EXECUTE a anon.


### Revisão de gestão de parceiros e renovação contratual (27/12/2026)

Foram revistas as RPC `admin_update_partner_account`, `admin_update_partner_contact`, `admin_update_partner_contract_renewal_f363` e `admin_update_partner_entitlement_status`, bem como os respectivos triggers de ciclo de vida e auditoria.

- Conta e contacto: exigem `partners.manage`, actor autenticado, motivo de alteração e validação dos campos essenciais; triggers gravam o estado anterior/posterior no registo de auditoria. A conta fechada é terminal. O contacto principal activo é protegido por índice único parcial por conta.
- Renovação contratual: exige `partners.contracts.manage`, responsável activo da plataforma quando indicado, estado renovável, motivo e data futura para `IN_PROGRESS`; a alteração gera trilho operacional. A revisão identificou falta de rejeição explícita de estado nulo, corrigida na migração `20261227140000_validate_partner_contract_renewal_status.sql`, aplicada ao Supabase.
- Entitlements: autorização diferenciada para exclusividade e outros direitos; os triggers validam transições, conta activa, datas e conflitos de exclusividade com bloqueio advisory.
- Grants verificados nas quatro RPC: EXECUTE para `authenticated`, não para `anon`; `search_path` fixo.

A validação estrutural foi feita no catálogo de produção. A execução negativa completa por papel e o teste CI para a nova migração ainda devem ser concluídos; não se considera a família integralmente fechada apenas com a revisão estática.


### Integração das correcções na cobertura CI (27/12/2026)

A cobertura isolada foi ampliada para executar a migração `20261227120000_fix_credit_wallet_adjustment_immutable_event_flow.sql` no job `credit-ledger-integrity`, com fixture de identidade Super Admin e testes de: ligação do evento à transacção no INSERT inicial, actualização única do saldo, repetição idempotente, preservação do trigger append-only e rejeição de utilizador autenticado sem papel administrativo.

A migração `20261227140000_validate_partner_contract_renewal_status.sql` foi acrescentada ao job `platform-staff-governance-e2e`, que já cobre renovação contratual e negação de utilizador comum. O verificador de cobertura de migrações passa a exigir 44 ficheiros revistos, incluindo ambas as migrações recentes.

O CI #4645 está pendente no momento desta actualização. A cobertura foi ligada ao workflow, mas a aprovação final depende da execução verde dos jobs.


### Revisão da RPC de cancelamento de serviços e reembolso (28/12/2026)

A análise de `admin_cancel_platform_service_order(uuid,text,text)` identificou ausência de reconciliação integral entre a encomenda e o pagamento M-Pesa associado. A função localizava o pagamento por referência e método, mas não confirmava que pertencia à mesma empresa, tinha o mesmo montante e moeda da encomenda. Também aceitava referência externa de reembolso sem uso para pagamentos por créditos ou cancelamentos ainda pendentes.

A migração `20261228090000_f311_validate_service_order_refund_payment_link.sql` foi aplicada ao Supabase e actualiza a RPC para:
- exigir correspondência exacta de empresa, montante, moeda e método entre encomenda e pagamento;
- rejeitar referência externa em reembolso de créditos e em cancelamento de pagamento pendente;
- rejeitar referências de reembolso já usadas nas tabelas de ajustes de serviços e publicidade ou em encomendas de publicidade;
- manter o controlo Super Admin, a imutabilidade do ajuste, o bloqueio de repetição por encomenda e o `search_path` fixo.

Verificação no catálogo de produção confirmou: EXECUTE para `authenticated`, ausência de EXECUTE para `anon`, guarda de correspondência de pagamento e guarda de colisão de referências. A contagem actual de colisões entre as tabelas de ajustes de publicidade e ordens de publicidade é zero.

A migração F3.11 está aplicada, mas ainda não tem fixture E2E isolada dedicada no CI. O CI #4646 verde é anterior a esta migração e não deve ser interpretado como teste desta alteração. A respectiva cobertura de regressão permanece pendente.


## Actualização — 28/12/2026 (F3.11 — reconciliação de estorno de serviços)

- A migração `20261228090000_f311_validate_service_order_refund_payment_link.sql` reforça a RPC `admin_cancel_platform_service_order`: exige correspondência exacta entre pagamento e encomenda (empresa, montante, moeda e método), impede referências de estorno aplicadas a pagamentos pendentes, bloqueia colisões/reutilização de referências e preserva a autorização Super Admin e a idempotência por encomenda.
- A alteração já se encontrava no HEAD de `main`; esta PR acrescenta agora uma fixture PostgreSQL isolada e verificações de definição, `search_path`, privilégios de execução e presença dos controlos críticos.
- A cobertura de migrações CI foi actualizada de 44 para 45 ficheiros, e o novo job `service-order-refund-link` foi incluído como dependência obrigatória do agregador `validate`.
- Os testes nesta PR são verificações estáticas da definição e grants da RPC sobre PostgreSQL isolado; não são apresentados como teste dinâmico completo de todos os ramos transaccionais.
- Nenhuma migração foi aplicada ao Supabase ligado, nenhum merge foi efectuado e não houve deploy/publicação. A PR permanece sujeita ao CI e revisão antes de qualquer integração.

## Actualização — testes semânticos de exclusividade Partner (28/12/2026)

- Foi ampliado o fixture `platform-staff-governance-e2e` para executar o trigger real de exclusividade F3.35.
- A cobertura verifica conflito entre organizações com normalização de maiúsculas/espaços, sobreposição temporal, bloqueio de activação posterior, intervalos adjacentes não conflituosos, âmbitos distintos, direitos da mesma organização, estados suspensos, datas inválidas e âmbito vazio.
- A verificação estrutural confirma que o trigger está associado a `partner_entitlements` e conserva o bloqueio transaccional por âmbito (`pg_advisory_xact_lock`).
- Esta ampliação cobre semântica de conflito e transições no PostgreSQL isolado; não é apresentada como ensaio de concorrência multi-sessão.
- A alteração segue em PR própria. Não houve merge, aplicação de migrações ao Supabase ligado, deploy ou publicação.

## Actualização — reconciliação de conta na liquidação de transferências Partner (28/12/2026)

A revisão da RPC `admin_confirm_partner_bank_transfer` identificou que a validação da ordem confirmava método, estado, ID de pagamento e montante, mas não comparava a organização da ordem (`partner_ad_payment_orders.account_id`) com a organização do pagamento financeiro (`financial_payments.partner_account_id`). Foi preparada uma migração correctiva que rejeita essa divergência antes de confirmar a transferência. O CI passa a verificar a presença desta guarda. A alteração segue em PR independente e não foi aplicada ao Supabase ligado.
