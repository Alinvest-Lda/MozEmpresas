# Reauditoria de segurança e privilégios — 21/12/2026

**Projecto Supabase:** `zikjvjzbbfzrelbkaaci`  
**Método:** consultas read-only ao catálogo PostgreSQL e leitura actualizada dos Security/Performance Advisors.  
**Alterações de produção:** nenhuma.

## 1. Resultado confirmado

| Verificação | Resultado |
|---|---:|
| Tabelas com RLS activo e sem políticas | 20 |
| Dessas tabelas com DML/SELECT directo concedido a anon/authenticated | 0 |
| Funções SECURITY DEFINER em public/private executáveis por authenticated | 83 |
| Destas, em public / private | 80 / 3 |
| Funções SECURITY DEFINER executáveis por anon | 0 |
| Funções SECURITY DEFINER sem search_path explícito | 0 de 141 |
| Funções SECURITY DEFINER sem search_path explícito | 0 de 141 |
| Protecção Auth contra passwords comprometidas | Desactivada |
| Avisos de foreign keys sem índice | 16 |
| Grupos com múltiplas políticas permissivas | 30 |
| Políticas com auth/current_setting reavaliado por linha | 12 |
| Índices sinalizados como não utilizados | 140 |

A consulta directa confirmou, para cada uma das 20 tabelas sem políticas, ausência de privilégios directos SELECT/INSERT/UPDATE/DELETE para `anon` e `authenticated`. O aviso RLS não prova, neste conjunto, exposição directa pela Data API. Não criar políticas genéricas só para eliminar o aviso.

A tabela `private.partner_access_grants` foi revalidada após a tranche forward-only: **RLS está activo**, não existem políticas e não há privilégios directos SELECT/INSERT/UPDATE/DELETE para `anon` ou `authenticated`. A migration histórica `20261217190000` permanece fora de ordem e não foi reaplicada nem teve o histórico reparado. A migration forward-only `20261221230000_b8_private_partner_access_grants_rls_forward.sql` foi efectivamente executada no âmbito da tranche de 20 SQL já aplicada; não voltar a executá-la.

## 2. Funções SECURITY DEFINER — tratamento por risco

A consulta directa mais recente encontrou 83 funções `SECURITY DEFINER` em `public`/`private` executáveis por `authenticated`: 80 em `public` e três em `private`. Nenhuma das 83 é executável por `anon`; nenhuma das 141 funções do inventário está sem `search_path` explícito. Entre as 83, 77 referenciam `auth.uid()` e nove também referenciam helpers de contexto Parceiro (grupos sobrepostos). As 46 funções com nome `admin_*` referenciam `auth.uid()` e `platform_members` ou `is_super_admin()`. A contagem representa superfície RPC autenticada, não vulnerabilidades comprovadas. O CI contém agora uma asserção estática de regressão para funções públicas `SECURITY DEFINER` expostas a `authenticated`; a validação directa completa foi executada no remoto e passou. O CI recebeu uma asserção estática de regressão para impedir que novas funções `SECURITY DEFINER` expostas a `authenticated` sejam adicionadas sem referência reconhecida a identidade/contexto e, para `admin_*`, sem referência a controlo de papel de plataforma. Isto continua a ser triagem estática, não prova de autorização correcta.

A consulta de catálogo agrupou as funções não `admin_*` e confirmou:
- As funções de contexto e operações de negócio usam identidade `auth.uid()` ou delegam a resolução de conta a helpers específicos.
- As seis RPCs de leitura do portal Parceiro não contêm necessariamente `auth.uid()` no corpo; dependem de `current_partner_account_id()` e do contexto activo. As expressões de escopo e grants foram verificadas estaticamente. O E2E `partner-read-rpcs-tenant-isolation` passou na execução `50844026511` (24/24 jobs), com duas organizações e identidades distintas, cobrindo membros, perfil, métricas, campanhas, catálogo/elegibilidade de créditos e direitos.
- As funções de convite e criação de conta devem ser verificadas com token expirado, replay, e-mail divergente e tentativa concorrente.
- As funções administrativas devem ser testadas por chamada RPC directa com utilizador normal, operador sem privilégio suficiente e Super Admin.

Não revogar EXECUTE em bloco. A alteração de grants pode quebrar fluxos legítimos e não substitui a validação semântica do corpo da função.

O relatório agregado actual também sinaliza 30 grupos de políticas permissivas. O PostgreSQL combina políticas permissivas aplicáveis com OR; a revisão deve considerar a expressão efectiva de cada tabela/comando e não eliminar políticas apenas para reduzir a contagem. Foram listados grupos em empresas, listagens, anexos/media, comércio, documentos/pagamentos, oportunidades, promoções e relações de parceiros.

## 3. Matriz de testes negativos ainda necessária

1. **Parceiros:** isolamento de leitura A/B nas seis RPCs confirmado por E2E. Permanecem por provar, neste mesmo nível E2E, os limites de acesso cruzado para alterações, oportunidades, documentos e membros.
2. **Convites:** token inválido/expirado, replay, e-mail diferente, membership já activa e duas reivindicações concorrentes.
3. **Admin:** chamadas directas a RPCs sensíveis por utilizador comum, staff sem escopo e Super Admin; confirmar identidade, papel, estado activo e motivo obrigatório.
4. **Financeiro:** acesso cruzado a pedidos, comprovativos, carteira, ledger e callbacks; confirmar isolamento por conta/empresa e privilégios service-role.
5. **Histórico:** UPDATE/DELETE directo bloqueado em tabelas append-only; confirmar que os triggers não impedem inserções legítimas de auditoria.
6. **RLS:** rever políticas permissivas por tabela/comando em conjunto, considerando semântica OR; não avaliar cada política isoladamente.

## 4. Auth e dependência de plano

O issue `auth_leaked_password_protection` permanece activo. É uma configuração de Supabase Auth, não uma migration SQL. A auditoria de 16/12 registou que a organização estava no plano Free e que a protecção Pwned Passwords requer Pro ou superior segundo a documentação consultada naquele momento. Confirmar o plano actual e a disponibilidade no Dashboard antes de marcar este item como resolvido.

## 5. Performance

O Performance Advisor sinaliza 16 foreign keys sem índice de cobertura. A lista inclui referências em `business_contact_interactions`, `business_contacts`, `partner_contracts`, `service_request_admin_events` e tabelas de configuração/auditoria. Não criar índices em massa sem verificar:
- se já existe índice equivalente com prefixo compatível;
- frequência de joins/deletes e cardinalidade;
- impacto de escrita e custo de construção;
- se a migration já tem efeito consolidado no remoto.

A validação de índices deve ser integrada na reconciliação de migrations, não executada como tarefa isolada sem análise.

## 6. Performance e composição de políticas

- 12 políticas apresentam avaliação por linha de `auth.<function>()`/`current_setting()`. O padrão `(select auth.uid())` pode reduzir reavaliações, mas qualquer alteração deve preservar exactamente o predicado e ser testada.
- 16 foreign keys sem índice de cobertura exigem análise de índices existentes e impacto de carga antes de criar novos índices.
- 140 índices são sinalizados como não utilizados. Não os remover sem janela de observação, análise de consultas e confirmação de que não suportam constraints ou workloads pouco frequentes.
- 30 grupos de múltiplas políticas permissivas exigem revisão combinada por tabela/comando, considerando a semântica OR.

## 7. Estado e decisão

- RLS sem políticas: **classificado**, sem privilégio directo de cliente observado; manter deny-by-default.
- `private.partner_access_grants`: **migration forward-only executada** na tranche já aplicada; RLS activo, sem políticas e sem privilégios directos de cliente. Não reexecutar.
- SECURITY DEFINER: **revisão semântica em curso**, sem revogação em massa.
- Isolamento de leitura Parceiro: **E2E A/B aprovado nas seis RPCs**; mutações, oportunidades, documentos e membros continuam a exigir prova negativa transversal.
- Auth leaked-password protection: **pendente de configuração/plano**.
- Foreign keys: **16 avisos pendentes de reconciliação e avaliação de carga**.
- Composição RLS/performance: **30 grupos de políticas permissivas, 12 políticas com initplan e 140 índices sem utilização observada**; revisão selectiva pendente.
- Produção: nenhuma alteração realizada.

Este relatório não declara o sistema seguro de forma global; delimita o que foi confirmado e o que ainda exige prova comportamental.


## 8. Actualização de validação E2E

A execução CI `50844026511`, no commit `c38efa1b906b8fbc5768cb447e788cb724a6513e`, terminou com 24/24 jobs aprovados. O teste de duas organizações passou nas seis RPCs de leitura. A confirmação directa ao catálogo remoto também mostrou `anon_effective=false` e `authenticated_effective=true` para cada RPC. Esta evidência fecha o risco específico de leitura cruzada nas seis funções testadas; não deve ser extrapolada para RPCs de mutação, oportunidades, documentos ou operações financeiras.


## 9. Reconciliação pós-release — 21/12/2026

A actualização do runbook de libertação confirma a execução efectiva das 20 migrations B8-T05/B6/RLS, incluindo a migration forward-only de RLS em `private.partner_access_grants`. O pós-flight estrutural confirmou RLS activo e os privilégios directos de cliente ausentes. Este ponto deixa de ser uma pendência de aplicação; a migration histórica fora de ordem e o desalinhamento dos timestamps do ledger continuam apenas como questão de rastreabilidade, sem repair ou SQL manual.

A reauditoria deve agora concentrar-se nas provas comportamentais que não decorrem do catálogo:
- E2E negativo para mutações Parceiro, documentos, membros e convites (replay, expiração, identidade divergente e concorrência).
- Chamadas directas às RPCs administrativas com identidades de privilégio insuficiente.
- Isolamento financeiro entre empresas/contas e imutabilidade dos registos append-only.
- Revisão selectiva dos grupos de políticas permissivas e índices, sem alterações em massa.
- Configuração Auth de protecção contra palavras-passe comprometidas, dependente da disponibilidade do plano.
- Smoke HTTP autenticado das Edge Functions e validação Sandbox sem pagamentos reais.

Os testes E2E já existentes no CI devem ser reutilizados; não reabrir migrations aplicadas nem repetir a verificação estrutural já concluída.
