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
