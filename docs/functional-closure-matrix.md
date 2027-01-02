# MozEmpresas — Matriz de fecho funcional e regras de negócio

**Estado:** auditoria funcional com verificação read-only adicional do esquema Supabase activo; não representa certificação de produção.  
**Base consultada:** branch `main` e consultas read-only ao projecto Supabase `zikjvjzbbfzrelbkaaci`. A matriz original foi elaborada em 2026-10-29; as actualizações posteriores estão identificadas por data e prevalecem sobre observações históricas que tenham sido corrigidas.  
**Objectivo:** estabelecer uma única referência de trabalho antes de retomar P0–P5, distinguindo regras definidas, implementação observada e validações ainda necessárias.

## 0. Estado de fecho em 01/01/2027

Esta secção prevalece sobre as tabelas mais antigas deste documento. Base: `main` em `8aee7c9e`, CI verde. "Provado" significa executado num browser contra uma réplica do esquema de produção, não em produção.

| Área | Código | Prova em réplica | Falta para operar em produção |
|---|---|---|---|
| Empresas, directório e perfis | Concluído | Provado | Passagem a produção; empresas reais |
| Produtos e serviços: oferta, pedido, negociação, conclusão, avaliação | Concluído | Provado | Passagem a produção. Hoje os visitantes não vêem ofertas no portal publicado |
| Oportunidades e candidaturas | Concluído | Provado | Passagem a produção; oportunidades reais |
| Verificação, certificação, dossiers e cartas | Concluído | Verificação provada | ALINVEST definir preços, documentos e validade |
| Créditos, carteira e serviços pagos | Concluído | Compra com créditos provada | Definir pacotes e preços; confirmar uma compra real de baixo valor |
| Pagamento móvel | Concluído | Só testes automáticos | Credenciais de produção e código de prestador; ensaio real |
| Publicidade | Concluído | Ensaiado na réplica: compra com créditos, exibição pública, pagamento confirmado e estorno | Definir formatos e preços; campanha real de ensaio |
| Parceiros (gestão interna) | Concluído | Ensaiado na réplica, por cargo: contrato, execução, factura, transferência com comprovativo, campanha no ar, relatório e renovação | Aplicar a base de dados em produção; dados reais |
| Administração por cargo | Concluído | Provado para todos os cargos | Passagem a produção |
| Suporte e mensagens de contacto | Concluído | Provado | Conta de email configurada para respostas directas |
| Renovações, facturas e exportação | Concluído | Provado: renovação somada, NUIT na factura, CSV e receita recorrente | Preencher NUIT, nome legal e taxa no ecrã; contabilista confirmar a validade das facturas |
| Avisos por email | Concluído | Fila e repetição provadas; nenhum email real enviado | `CRON_SECRET`, `SMTP_USER` e `SMTP_PASSWORD`; activar no ecrã |
| Verificação em dois passos | Concluído | Provado, incluindo acesso directo à API só com password | Cada membro da equipa activa na primeira entrada |
| Termos e privacidade | Texto preliminar | — | Aprovação da ALINVEST |
| Coerência visual | Concluída | 77 páginas revistas a 1280 e 390 px | Passagem a produção |

### Publicação

A última publicação é `21d61ef2`, de 21/12/2026. `main` está muito à frente, por isso é necessária uma nova publicação, na ordem de [`operations/production-database-release.md`](operations/production-database-release.md): auditoria, cópia de segurança, base de dados, aplicação e verificação. Publicar só a aplicação deixaria páginas a falhar por falta das alterações da base de dados. Nada disto foi executado e cada escrita em produção exige autorização do proprietário.

## 1. Como interpretar esta matriz

- **Definido**: a regra está documentada ou é explícita no modelo de dados/código.
- **Parcial**: existe parte do fluxo, mas o ciclo completo ou os efeitos transversais não estão comprovados.
- **A validar**: exige testes, inspecção adicional do esquema activo ou confirmação de operação.
- **Não declarar concluído**: não existe evidência suficiente para fechar o fluxo.

Esta revisão é documental e estática. A presença de uma página, acção de servidor, tabela ou migração não prova, por si só, que o fluxo funciona em produção.

## 2. Decisões de produto preservadas

1. MozEmpresas é um directório empresarial e balcão digital para descoberta de empresas, produtos e serviços em Moçambique.
2. O produto final-user cobre directório, perfis empresariais, marketplace, gestão de empresas/acessos, serviços MozEmpresas, publicidade e funcionalidades de conta.
3. O módulo Concursos foi removido e não deve ser reintroduzido como parte deste fecho.
4. O módulo de Parceiros é uma área distinta: o parceiro é uma entidade própria, não uma empresa que gere um portefólio de terceiros.
5. O Super Admin controla a operação global, moderação, contas de parceiro, oportunidades, publicidade, monetização e suporte.
6. Não declarar pagamentos reais integrados ou validados quando o código só cria pedidos/registos pendentes ou depende de validação manual.
7. Não executar migrações em produção, reparar o histórico de migrações ou alterar RLS sem reconciliação e plano explícito.
8. Manter compatibilidade com PostgreSQL e evitar dependência desnecessária de funcionalidades específicas de fornecedor.

## 3. Matriz por módulo

| ID | Módulo / processo | Regra de negócio a fechar | Evidência observada no repositório | Estado de fecho | Critério de aceitação |
|---|---|---|---|---|---|
| F01 | Identidade e estado da conta | Só utilizadores autenticados e activos executam operações permitidas ao seu papel. | Há verificações de autenticação e estado de perfil em várias acções; a cobertura é distribuída por módulos. | Parcial / validar transversalmente | Testes de sessão ausente, conta inactiva, utilizador normal, gestor de empresa, parceiro e Super Admin em cada fluxo crítico. |
| F02 | Empresa e gestores | Cada operação empresarial verifica associação e papel no servidor/base de dados. | Existem `businesses`, `business_members`, helpers de permissões e políticas RLS. | Parcial / validar | Matriz de permissões por papel; testes cruzados com duas empresas e utilizadores não associados; verificar convites, remoção, suspensão e arquivo. |
| F03 | Directório público | Apenas perfis e ofertas publicáveis são expostos; os dados públicos não revelam informação privada. | Directório e perfis públicos existem; há migrações de hardening de perfis e políticas. | Parcial / validar | Testes anónimos/autenticados; campos públicos explicitamente allowlisted; contas e ofertas suspensas não aparecem. |
| F04 | Marketplace — publicações | Oferta passa por rascunho, publicação, edição permitida, arquivo/remoção, respeitando propriedade e validação. | `lib/commerce/actions.ts` cria ofertas em `DRAFT`, valida campos, empresa, anexos e autorização. | Parcial | Testar CRUD com anexos reais em ambiente isolado, estados, limpeza de ficheiros, falhas parciais e visibilidade pública. |
| F05 | Marketplace — pedido comercial | Comprador e vendedor têm acesso correcto; transições da negociação, pagamento e execução são válidas e ficam registadas. | A negociação comercial usa RPC com bloqueio da linha e histórico; a interface e a camada de servidor passam a limitar os estados de pagamento e execução a transições explícitas. A nova migration `20261219190000_b9_marketplace_progress_state_machine.sql` reforça as mesmas regras na base de dados, incluindo restituição antes do cancelamento de uma negociação paga. A plataforma continua a registar intenção comercial, sem processar pagamentos/liquidação entre comprador e vendedor. | Parcial / migration pendente de aplicação e E2E | Aplicar a migration após aprovação; validar transições, cancelamento, restituição, concorrência, histórico, notificações e isolamento entre comprador e vendedor. Preservar a regra: negociação e pagamento entre as partes decorrem fora do MozEmpresas. |
| F06 | Serviços MozEmpresas | Serviço activo pode ser solicitado/contratado; estados, preço, vigência e cancelamento são coerentes. | Existem catálogo, pedidos e acção de checkout; contratação com créditos usa RPC; M-Pesa cria ordem e pagamento pendentes. Em 10/11 foi criada máquina de estados para `service_requests`, aplicada à acção administrativa com compare-and-set e testes unitários; `CANCELLED` foi alinhado ao check activo. | Parcial | Executar CI e testar autorização/concorrência em PostgreSQL isolado; fechar pagamento, activação, expiração, renovação, notificações e histórico. |
| F07 | Créditos e carteira | Créditos só são creditados após confirmação de pagamento; consumo é atómico e rastreável. | Existe pedido de compra de créditos com comprovativo opcional/obrigatório conforme método; há carteiras e transacções. | Parcial / risco financeiro | Confirmar fluxo de aprovação/recusa, idempotência, crédito uma única vez, reconciliação, histórico e tratamento de comprovativos; testar concorrência. |
| F08 | Publicidade para empresas | Produto, preço, capacidade, datas, alvo, pagamento e entrega são consistentes. | Catálogo de produtos e RPC de compra com créditos; pedidos/campanhas M-Pesa; validação de eventos publicitários. | Parcial / risco comercial | Testar capacidade concorrente, períodos sobrepostos, elegibilidade, moderação, pagamento confirmado, activação, expiração e métricas. |
| F09 | Publicidade para parceiros | Campanhas e produtos de parceiro pertencem à conta parceira certa e respeitam entitlement/permissões. | Migrações de produtos/campanhas/alvos/entitlements e políticas RLS existem no histórico. A visão geral e a área de publicidade contam como activas apenas campanhas em estado ACTIVE dentro do período efectivo; a visão geral consulta pedidos pendentes com contagem exacta, sem truncar o indicador aos oito registos mais recentes. | Parcial / dependente de conta de parceiro | Verificar o esquema real, associação à conta, ciclo de pedido-aprovação-pagamento-entrega e isolamento entre duas contas parceiras; reconciliar os indicadores com campanhas fora da vigência e volumes de pedidos superiores ao limite de listagem. |
| F10 | Oportunidades de parceiros | Só a conta autorizada gere as suas oportunidades; candidatos submetem dentro da janela e estados válidos. | A criação e edição do conteúdo usam `partner_save_opportunity_f377`, com autorização owner, bloqueio da linha, validação dos campos/datas e transição de estado na mesma transacção; alterações de estado e candidaturas mantêm RPCs atómicas próprias. | Parcial / migration pendente de release e E2E | Aplicar a migration após reconciliação/aprovação; validar criação, edição em todos os estados, publicação, candidatura, notificações e isolamento entre contas. |
| F11 | Conta Parceiro e utilizador único | Cada organização Parceiro tem exactamente um utilizador activo. Criação, activação, revogação e substituição do responsável preservam a associação e o histórico. | `partner_accounts`, `partner_account_members` e `private.partner_access_grants`; índice único parcial por conta e por utilizador; claim cria membership `owner`; Super Admin lista e revoga o acesso com motivo auditado; novo convite só é possível após libertar a conta; utilizador recebe notificação de revogação. | Implementação do ciclo principal concluída; validação reservada | Fechar recuperação operacional do acesso e procedimentos de substituição assistida. Os testes de convite, replay, concorrência e isolamento ficam para a fase final. |
| F12 | Serviços e exclusividades de parceiro | Elegibilidade, condições e período são representados como direitos verificáveis da conta. | Administração permite atribuir e suspender direitos; a RPC `partner_entitlements_list` limita a leitura à conta autenticada. O portal passa a apresentar tipo, âmbito, descrição, vigência e estado efectivo, distinguindo benefícios futuros e períodos terminados. A criação administrativa interpreta datas locais como `Africa/Maputo` (UTC+02:00), valida calendário e ordem temporal. | Parcial / validar execução e efeitos comerciais | Confirmar que cada entitlement activa/desactiva efectivamente serviços, publicidade ou inteligência elegíveis; validar conflitos de exclusividade, suspensão da conta, expiração automática e notificações no ambiente isolado/E2E. |
| F13 | Inteligência e desempenho | Métricas são derivadas de dados reais, com definições, período e limites de agregação. | A especificação do parceiro exige fontes reais e separa dados observados, calculados e interpretações. | A validar | Cada indicador tem consulta/fonte, fórmula, janela temporal, regras de privacidade e teste de reconciliação; sem fonte, não mostrar métrica. |
| F14 | Super Admin e moderação | Cada acção é autorizada, transita de estado permitido, deixa histórico e produz efeitos relacionados. | Páginas e acções administrativas existem; contexto Super Admin valida papel; relatórios anteriores reconhecem cobertura incompleta de auditoria. | Parcial / prioridade alta | Inventariar todas as acções administrativas; verificar transições, autorização, resultado de update, auditoria, notificações e reversão/compensação. |
| F15 | Suporte | Ticket e mensagem inicial são consistentes; respostas e estados reflectem quem deve agir. | Criação de ticket e mensagem inicial são separadas com limpeza compensatória; resposta de staff actualiza estado. | Parcial | Testar concorrência e falhas entre mensagem/estado; definir estados, reabertura, encerramento, acesso, tempos e histórico. |
| F16 | Notificações | Eventos relevantes geram notificações correctas sem expor dados a outros utilizadores. | Notificações agora cobrem mensagens de suporte (trigger duplicado removido), atribuição/estado de operações do backoffice Parceiro, governação administrativa da conta, revogação de acesso Parceiro e transições de pedidos de créditos, ordens/pedidos de serviço, campanhas e cobranças de parceiros. | Implementação ampliada; mapa global ainda parcial | Completar matriz evento→destinatário→conteúdo→destino para restantes fluxos (pagamentos M-Pesa, marketplace, moderação, anúncios empresariais e alertas de conta); testes de falha, duplicação, leitura e isolamento ficam para a fase final. |
| F17 | Auditoria operacional | Operações críticas identificam actor, acção, objecto, momento e resultado. | Há estrutura de auditoria; relatórios anteriores dizem que a cobertura global não foi comprovada. | Parcial / prioridade alta | Matriz de eventos auditáveis, testes de escrita e protecção contra alteração indevida; cobrir operações financeiras, moderação, acesso e estados. |
| F18 | Pagamentos e reconciliação | Estados de pedido, pagamento e serviço/campanha não se contradizem; callbacks são idempotentes. | O checkout M-Pesa consultado cria `PENDING_PAYMENT` e registo `PENDING`; não foi comprovada integração real end-to-end nesta auditoria. | Não fechado | Só fechar após integração configurada e testes de sucesso, falha, timeout, callback repetido, valor/referência incorrectos, cancelamento e reconciliação. |
| F19 | Anexos e Storage | Tipo, tamanho, autorização, ciclo de vida e limpeza são controlados. | Há validações de MIME/tamanho e compensação em algumas acções; Storage e PostgreSQL não são transaccionais. | Parcial | Testes com ficheiros reais, falhas ambíguas, remoção, permissões de leitura, ficheiros órfãos e limites no servidor. |
| F20 | Pesquisa, favoritos e alertas | Filtros guardados correspondem à definição de pesquisa e só notificam sobre resultados elegíveis. | Migrações de pesquisas guardadas/favoritos/alertas e correcções de filtros existem. | Parcial / validar | Testes por tipo de oportunidade, filtros combinados, alteração de publicação, duplicação e opt-out. |
| F21 | Configuração, dados e migrações | O esquema no ambiente corresponde ao histórico e às migrações aprovadas. | Relatório P2 indica que o hardening está no repositório, mas ainda não aplicado; recomenda exportação nativa e reconciliação. | Bloqueador de validação | Exportar esquema nativo, comparar tabelas/funções/políticas/triggers/índices e ledger; testar migrações numa base isolada antes de qualquer aplicação. |
| F22 | CI, integração e produção | Build verde é distinto de teste funcional, integração e validação de produção. | Existem testes unitários para máquina de estados e validação de eventos; relatórios registam testes end-to-end pendentes. | Parcial | CI cobre regras críticas; ambiente isolado cobre RLS/SQL; smoke test documentado cobre percursos; resultados e commit ficam registados. |

## 3.1. Evidência de verificação do esquema activo (2026-10-29)

Consultas read-only ao projecto Supabase activo confirmaram que `partner_accounts`, `partner_account_members`, `private.partner_access_grants`, `credit_purchase_requests`, `platform_service_orders`, `financial_payments`, `business_promotions`, `partner_ad_campaigns`, `advertising_requests`, `support_tickets` e `platform_members` existem. As tabelas públicas verificadas têm RLS activado; `private.partner_access_grants` não tem RLS activado, mas reside no schema `private` e a migração de referência revoga privilégios directos a `anon` e `authenticated`. Os estados financeiros e de publicidade estão definidos por checks na base de dados, incluindo `credit_purchase_requests` (`REQUESTED`, `PAYMENT_PENDING`, `PAID`, `REJECTED`, `CANCELLED`), `platform_service_orders` (`PENDING_PAYMENT`, `PAID`, `PROCESSING`, `COMPLETED`, `CANCELLED`, `FAILED`) e `partner_ad_campaigns` (`DRAFT`, `REQUESTED`, `APPROVED`, `ACTIVE`, `PAUSED`, `ENDED`, `REJECTED`). Isto confirma a existência de estruturas e enumerações, não a conclusão dos fluxos end-to-end.

**Achado histórico — corrigido em 2026-12-19:** a leitura read-only da função activa `current_partner_account_id()` confirmou que actualmente valida utilizador autenticado, membership activa, conta parceira activa e com portal habilitado, perfil `user_type='parceiro'` e `account_status='ACTIVE'`, e exactamente um contexto elegível. A observação de 2026-10-29 acima fica preservada apenas como histórico; não representa o estado actual. Não foi alterada a base de dados nesta verificação.

## 3.2. Achados activos de segurança

A verificação read-only e o Security Advisor de 2026-10-29 identificaram tabelas de parceiro com RLS activo mas sem políticas, funções `SECURITY DEFINER` expostas por RPC e a protecção contra palavras-passe comprometidas desactivada. Estes pontos foram registados com detalhe, impacto e critérios de aceitação em [`docs/functional-closure-live-findings-2026-10-29.md`](./functional-closure-live-findings-2026-10-29.md). Não foram feitas alterações ao banco de dados; não revogar funções nem adicionar políticas em massa sem análise por fluxo.

**Actualização read-only de 2026-12-19:** o Security Advisor devolveu 20 tabelas com RLS activo e sem políticas, 76 funções `SECURITY DEFINER` executáveis por `authenticated` e um aviso de protecção contra palavras-passe comprometidas desactivada. Estes valores substituem os números históricos acima para a leitura de 19/12, mas não classificam automaticamente cada ocorrência como vulnerabilidade. A revisão deve continuar função a função, confirmando grants, actor, tenant, `search_path` e consumidores. O estado detalhado e os limites de interpretação estão em [`docs/functional-closure-live-findings-2026-10-29.md`](./functional-closure-live-findings-2026-10-29.md), secção 7.

## 3.3. Testes de regressão do módulo de Parceiros

Foi acrescentado um plano inicial de testes para contexto da conta, estado de perfil/conta/membership, isolamento entre contas, papéis, convites e operações com créditos: [`docs/architecture/partner-module.md`, secção 8](./architecture/partner-module.md). Os casos devem ser executados em staging antes de qualquer migration; não foram executados em produção.

## 4. Regras transversais obrigatórias

### 4.1 Estados
Cada processo deve ter um catálogo de estados e uma tabela de transições com:
- estado de origem;
- estado de destino;
- actor autorizado;
- pré-condições;
- efeitos secundários;
- evento de auditoria;
- notificações;
- comportamento em falha.

Uma validação de enumeração não basta: também é preciso validar se a transição é permitida a partir do estado actual.

### 4.2 Operações financeiras
- Um pedido de pagamento não é um pagamento confirmado.
- Um comprovativo carregado não é prova automática de liquidação.
- A mesma referência/callback não pode gerar créditos ou activar serviços mais de uma vez.
- O consumo de créditos, o registo da transacção e a criação da campanha/ordem devem ser atómicos na base de dados quando pertencem à mesma operação.
- Reembolsos e reversões devem produzir movimentos compensatórios, sem apagar o histórico original.

### 4.3 Multi-tenancy e autorização
- Toda a operação de negócio valida autorização no servidor e/ou base de dados; a UI não é uma fronteira de segurança.
- Utilizadores de uma empresa não podem aceder a outra empresa por alteração de IDs.
- Gestores de uma conta parceira não podem ler ou alterar outra conta parceira.
- Operações de Super Admin usam verificação centralizada e ficam auditadas.
- Não alterar RLS existente sem analisar dependências, migrações e risco de regressão.

### 4.4 Falhas parciais
Para fluxos que atravessam base de dados, Storage, notificações ou fornecedor de pagamentos, definir:
- ordem das operações;
- ponto de confirmação;
- compensação ou retry;
- idempotência;
- estado visível ao utilizador;
- alerta operacional.

## 5. Prioridade de fecho funcional

### F0 — Bloqueadores antes do fecho
1. Reconciliar documentação com código e esquema real.
2. Fechar modelo de conta de parceiro e gestores.
3. Definir o ciclo financeiro real versus manual/simulado.
4. Fechar transições e permissões de publicidade, serviços e marketplace.
5. Confirmar estado do esquema e migrações sem alterar produção.

### F1 — Processos operacionais
6. Fechar Super Admin, moderação e auditoria.
7. Fechar notificações e suporte.
8. Fechar anexos e limpeza de falhas.
9. Fechar métricas e fontes de dados.

### F2 — Prova de conclusão
10. Testes automatizados das regras críticas.
11. Testes de integração com utilizadores e empresas distintos.
12. Smoke tests em ambiente de teste.
13. Actualizar o estado de implementação apenas com evidência reproduzível.

## 6. Documentos de execução relacionados\n\n- [Inventário de estados e transições](business-state-transition-inventory.md) — estados encontrados, transições conhecidas e lacunas por processo.\n\n## 7. Próximas acções desta roadmap

| Acção | Entrega | Estado |
|---|---|---|
| R1.1 | Publicar esta matriz como referência funcional única | Em execução |
| R1.2 | Corrigir README e estado de implementação para apontarem para a matriz e não confundirem deploy com fecho funcional | Pendente |
| R1.3 | Fazer inventário de estados/transições por módulo e assinalar divergências | Pendente |
| R1.4 | Reconciliar o modelo de parceiros com as migrações do repositório e o esquema activo | Pendente; exige acesso de leitura ao esquema activo |
| R1.5 | Definir contrato de pagamento/monetização com estados explícitos | Pendente |
| R1.6 | Mapear eventos de auditoria e notificações | Pendente |
| R1.7 | Converter lacunas prioritárias em plano de implementação testável | Pendente |

## 8. Limitações conhecidas desta revisão

- Não foram executados testes de browser ou end-to-end nesta etapa.
- Não foi consultado o esquema actual da base de dados nesta execução. Existe no repositório um inventário de esquema capturado em 25/10/2026 (59 tabelas) e uma reconciliação de histórico, mas a documentação declara que o inventário não é um `pg_dump` nativo; é necessário confirmar o estado actual por leitura e obter exportação nativa.
- Não foi confirmada uma integração real de pagamento.
- Não foi confirmada a aplicação de migrações pendentes.
- O estado “parcial” significa falta de prova de fecho, não necessariamente que toda a funcionalidade esteja avariada.


## 3.4. Achados de autorização e convites do módulo de Parceiros

A revisão estática das migrações de convite, helpers de contexto e acções de oportunidades identificou que o convite não guarda uma conta-alvo e que a resolução da conta actual pode ser ambígua se houver várias memberships elegíveis. A análise, evidência e plano de correcção sem alterações à produção estão em [`docs/partner-authorization-findings-2026-10-31.md`](partner-authorization-findings-2026-10-31.md). Tratar a gestão de gestores como lacuna até o convite para uma conta existente e os testes de isolamento serem implementados e validados. O contrato técnico foi documentado em [`docs/architecture/partner-manager-invitations.md`](./architecture/partner-manager-invitations.md).


## 3.5. Actualização de segurança e transições (2026-10-31)

A consulta read-only actualizada confirmou que `private.partner_access_grants` está com RLS desactivado e que o Security Advisor assinala quatro tabelas sem políticas RLS e funções `SECURITY DEFINER` expostas a papéis autenticados/anónimos. Os detalhes e a sequência segura estão em [`docs/functional-closure-live-findings-2026-10-29.md`](functional-closure-live-findings-2026-10-29.md), secção 6. Nenhuma alteração de base de dados ou de Auth foi aplicada.

No código, foram introduzidas máquinas de transição explícitas para oportunidades e candidaturas de parceiros. As acções agora validam estado actual → destino e usam o estado actual como condição da actualização, para rejeitar transições inválidas e actualizações concorrentes obsoletas. A UI de candidaturas apresenta apenas transições permitidas e já não permite ao parceiro marcar uma candidatura como retirada. Foram acrescentados testes unitários para as regras. **A execução desses testes, typecheck, lint e build ainda precisa de confirmação do CI.** O fecho end-to-end continua bloqueado pela reconciliação das migrações e validação de autorização/RLS em ambiente isolado.


A correcção de transições de 31/10 também abrange `listings` do marketplace: criação de máquina de estados, validação nas acções de edição/alteração de estado, updates condicionais contra concorrência e opções de UI limitadas aos destinos válidos. Testes unitários adicionados; o CI dos commits mais recentes ainda está em execução. A validação SQL/RLS e end-to-end permanece pendente.


## 5. Actualização da Fase 1 — verificação de 2026-11-10

A revisão read-only mais recente está documentada em [Fecho da Fase 1 do roadmap de lançamento](./phase-1-architecture-closure-2026-11-10.md). Esta actualização substitui apenas os snapshots datados anteriores quando houver evidência mais recente; não declara os fluxos funcionais concluídos.

- A migration `20261101111659_harden_partner_account_memberships` consta do ledger activo. O helper de contexto exige exactamente uma membership elegível, membership activa, conta `ACTIVE` e perfil de parceiro `ACTIVE`.
- A adição directa de gestores continua bloqueada. O modelo de convite existente não identifica conta de destino nem papel, pelo que não deve ser usado para associar gestores a uma conta existente.
- A contagem SQL e a API de listagem foram novamente comparadas: ambas devolvem 68 versões únicas, sem divergência. A diferença 68/67 observada na primeira leitura não se confirmou.
- A migration `20261102190000_atomic_direct_ad_purchase.sql` existe no repositório e tem teste isolado no CI, mas não aparece entre as versões do ledger de produção consultadas.
- O Security Advisor de 10/11 reportou RLS activo sem políticas em `partner_accounts`, `partner_account_members`, `contact_messages` e `public_rate_limits`; também sinalizou 4 funções SECURITY DEFINER para `anon`, 21 para `authenticated` e protecção contra palavras-passe comprometidas desactivada. Não foram criadas políticas nem revogados grants em massa.
- Foi criado `lib/monetization/state-catalog.ts` e respectivo teste para alinhar os estados de compras de créditos, pagamentos e ordens de serviço aos checks activos do PostgreSQL. O catálogo não presume transições.

**Estado F21 — migrações:** a contagem do ledger está reconciliada entre SQL e API (68/68); continua pendente a correspondência um-para-um entre todos os ficheiros SQL e o esquema nativo.
**Estado F11 — parceiro:** contexto e membership reforçados; convite de gestor para conta existente ainda não implementado.
**Estado F07/F18 — financeiro:** vocabulário de estados alinhado em TypeScript; idempotência, reconciliação e confirmação end-to-end continuam por provar.


## 3.3. Actualização de implementação — conta Parceiro (24/11/2026)

A regra de produto foi consolidada para **um utilizador activo por organização Parceiro**, substituindo a proposta anterior de múltiplos gestores. A função `current_partner_account_id()` exige membership activa, conta activa, portal habilitado e perfil de parceiro activo. A activação inicial atribui o papel `owner`. O Super Admin pode consultar memberships activas e revogar um acesso com motivo obrigatório; a revogação desactiva a membership e regista `ACCESS_REVOKED` no histórico institucional, sem apagar conta ou dados. A interface administrativa só apresenta contas elegíveis sem utilizador activo para novos convites.

Esta actualização descreve implementação estrutural. Não declara a validação integrada concluída.


## 3.4. Actualização de implementação — notificações e governação (25/11/2026)

Implementação adicional no Supabase:
- Notificação ao utilizador quando o Super Admin suspende/reactiva a conta, trata pedido de eliminação ou inicia recuperação de password, usando o stream canónico `account_admin_audit_log`.
- Notificação ao utilizador Parceiro quando o acesso organizacional é revogado, com motivo e referência da organização.
- Notificações por transição de estado para pedidos de compra de créditos, ordens de serviço, pedidos de serviço, campanhas e cobranças de publicidade de parceiros.
- Removido o trigger duplicado de mensagens de suporte; mantém-se o trigger anterior, que distingue destinatário atribuído e restantes Super Admins.
- As notificações são inseridas na mesma transacção da alteração de estado ou evento de auditoria, através de triggers PostgreSQL. Não há dependência de envio de email/SMS para a persistência da notificação interna.

Migrations: `f337_account_governance_and_partner_revocation_notifications`, `f338_remove_duplicate_support_message_notifications`, `f339_business_service_and_partner_lifecycle_notifications`, `f340_use_canonical_account_audit_for_notifications`.

Esta tranche é implementação estrutural. Não foram executados testes integrados ou validações finais.


A cobertura de oportunidades foi ampliada: a alteração do estado de uma candidatura notifica o candidato, e a alteração do estado de uma oportunidade notifica o respectivo titular. O evento de submissão de candidatura já tinha notificação própria para o titular, pelo que esta tranche cobre a fase posterior de acompanhamento.


## 3.5. Correcção de sequência e reconciliação de notificações (25/11/2026)

A referência funcional histórica alcançou F3.73 antes das migrações com sufixos `f337`–`f341`. Esses sufixos são nomes/identificadores de migração, não novos números da sequência funcional. Não reiniciar a sequência em F3.37 nem contabilizar essas migrações como intervenções funcionais F3.37–F3.41.

A função activa `notify_support_message_recipient()` e o trigger `notify_support_message_recipient_trigger` mantêm a notificação bilateral da Central de Suporte. O trigger adicional F3.73 foi removido para evitar duplicação; a funcionalidade não foi perdida. Em `service_requests`, a F3.72 já regista histórico e notifica atomicamente. Foi removido o trigger genérico sobreposto `service_request_status_notification`, mantendo-se o trigger atómico F3.72 e a função genérica para os restantes fluxos que ainda a utilizam. Migração correctiva: `20261124220337_reconcile_service_request_notification_ownership.sql`.

Não foram executados testes ou validações finais. A referência global permanece em **89% provisórios**, sem recalcular ou aumentar a percentagem nesta correcção.


### Candidaturas a oportunidades — reconciliação de notificações (25/11/2026)

A F3.72 já combinava histórico de estado e notificação do candidato em `capture_opportunity_application_event`. Foi removido o trigger posterior duplicado `opportunity_application_status_notification` e mantida a notificação no fluxo transaccional de captura, sem auto-notificação ao próprio actor. Migração: `20261124220709_consolidate_opportunity_application_status_notifications.sql`. Não foram executados testes/validações.


### Correcção cronológica adicional (25/11/2026)

A leitura integral dos nomes das migrações posteriores confirmou que a sequência funcional avançou depois da F3.73: **F3.74** (`20261124182000_f374_atomic_commerce_order_transitions.sql`) e **F3.75** (`20261124214209_f375_enforce_single_active_partner_user_per_organization.sql`). Assim, F3.73 é um marco histórico confirmado, mas não o último marco. O último identificador funcional explícito localizado no histórico de migrações é **F3.75**. Os sufixos f337–f341 das migrações subsequentes continuam a ser identificadores técnicos locais e não devem ser usados para reiniciar a sequência. A referência global de fecho permanece em 89% provisórios.


## 3.6 — E2E cleanup/alignment tranche (25/11/2026)

- Removed the legacy custom M-Pesa HMAC webhook route, helper and associated unit test because the custom payload/signature contract was not confirmed as Vodacom's callback contract. No callback listener is enabled.
- Removed callback-only MPESA_MERCHANT_CODE example configuration; Open API routing continues to use MPESA_SERVICE_PROVIDER_CODE.
- Partner account UI now reflects a single active user; opportunity actions require owner role only. Multi-manager UX/authorization is not a product feature under the current rule.
- No mass migration deletion. Repo has 191 migration files vs 206 Supabase ledger entries; divergent names/versions require content-and-effect mapping.
- Read-only privilege check: private.partner_access_grants has RLS disabled, but anon/authenticated lack schema USAGE and all tested direct table privileges. Review remains; this is not a confirmed direct API exposure.
- Partner Intelligence limited to factual activity metrics until external data sources and methodology are implemented; Marketplace remains off-platform intent/negotiation; Contests remain removed.


## 11. Actualização — gravação atómica de oportunidades Parceiro (19/12/2026)

Foi identificado que o formulário de nova oportunidade não libertava o estado de carregamento/autorização para o responsável único quando não existia parâmetro de edição; adicionalmente, a criação gravava directamente na tabela enquanto a edição tentava `UPDATE` directo, operação deliberadamente bloqueada pela política owner-only. O formulário foi alinhado para validar o responsável também na criação e usar a RPC `partner_save_opportunity_f377` para criar/editar conteúdo e estado numa única transacção. A RPC valida a conta e o papel `owner`, bloqueia a oportunidade durante a edição, valida campos/taxonomia/janela de publicação e impede transições inválidas. A interface apresenta acções compatíveis com o estado actual, incluindo edição de conteúdo em publicações encerradas/arquivadas sem reabrir o estado.

Migration adicionada ao repositório: `20261219180000_b8_partner_opportunity_save_rpc.sql`. **Não aplicada em produção, não houve deploy e não foram executados testes**, em conformidade com as regras de release e validação transversal. O fluxo permanece parcial até reconciliação/aprovação da migration e validação E2E.


## 19/12/2026 — direitos e exclusividades no workspace Parceiro

O portal passa a expor os direitos atribuídos à conta com tipo, âmbito, descrição, vigência em hora de Maputo e estado interpretado face ao período (incluindo benefícios agendados e períodos terminados cuja rotina de expiração ainda não tenha actualizado o estado persistido). O indicador de benefícios activos considera simultaneamente o estado e a janela de validade. No backoffice, a criação converte explicitamente `datetime-local` de Maputo para UTC+02:00, rejeita datas de calendário inválidas e compara instantes normalizados, evitando dependência do fuso horário do servidor. Não houve alteração de esquema, aplicação de migration, testes ou deploy. A elegibilidade efectiva dos catálogos e o efeito operacional dos entitlements continuam por validar.


## 19/12/2026 — revogação de convites empresariais

O ciclo de convites de equipa passa a contemplar revogação explícita de convites ainda pendentes. A implementação acrescenta estado de revogação, actor e motivo na auditoria; a aceitação rejeita convites revogados e a gestão permite revogar apenas convites pendentes, mediante justificação. A migration está preparada no repositório, mas depende de aplicação na base de dados de produção. Até essa aplicação, a revogação não fica activa em produção. Não foram executados testes nem deploy.


## 3.6. Acompanhamento do comprador no marketplace (2026-12-19)

Foi acrescentado um percurso próprio para o comprador consultar cada pedido comercial, com controlo de acesso por utilizador comprador ou empresa que representa. O detalhe reúne itens solicitados, empresa vendedora, estado da negociação, estados de pagamento/execução registados pela parte vendedora e histórico de eventos. A interface explicita que o MozEmpresas apenas regista actualizações comunicadas pelas partes; negociação, facturação, pagamento, entrega e execução decorrem fora da plataforma. O fluxo não altera o modelo comercial nem introduz processamento financeiro na plataforma. A validação E2E e a confirmação das políticas de acesso continuam reservadas à fase transversal final.


## 3.7. Acompanhamento partilhado de pedidos por comprador e vendedor (2026-12-19)

O detalhe do pedido passou a servir os dois intervenientes autorizados: comprador (utilizador ou empresa que representa) e vendedor (gestor da empresa associada aos itens). O acesso é verificado no servidor contra a identidade do comprador ou a capacidade efectiva de gerir pelo menos uma empresa vendedora; a leitura continua sujeita às políticas RLS existentes. A área de negociações recebidas liga cada pedido ao mesmo histórico, evitando percursos separados e divergentes. Utilizadores sem relação com o pedido recebem a resposta de não encontrado. Não foram alteradas políticas ou dados de produção.


## 3.8. Correcção da privacidade das notificações de suporte (19/12/2026)

Foi identificada uma regressão na função `notify_support_message_recipient()`: a actualização posterior de notificações não bloqueantes voltou a incluir excertos do corpo das mensagens nos registos de notificação, contrariando a regra de privacidade introduzida pela F3.64. A migration `20261219210000_b11_restore_support_notification_privacy.sql` restaura notificações sem conteúdo da conversa, mantendo o encaminhamento para o responsável activo ou para a equipa Super Admin e o registo não bloqueante de falhas de entrega. O conteúdo integral continua disponível apenas na conversa autenticada.

A migration está preparada no repositório e **não foi aplicada em produção**. A correcção só terá efeito no ambiente activo após reconciliação e autorização de release. Não foram executados testes nem deploy.


## 3.9. Visibilidade administrativa da entrega de serviços (21/12/2026)

O centro de controlo administrativo passa a consultar o registo formal de entrega associado a cada pedido de serviço e a apresentar o resumo, a justificação do fecho, o responsável e a data de conclusão. Se a consulta falhar, o painel assinala a indisponibilidade; se um pedido surgir como concluído sem registo de entrega, apresenta uma ocorrência explícita em vez de sugerir que a evidência existe. A vista do solicitante já apresentava o resumo da entrega, pelo que esta alteração fecha a leitura operacional dos dois lados sem criar um segundo registo.

Não houve alteração de esquema nem escrita em dados de produção. Não foram executados testes nem deploy.


## 3.12. Operação segura da fila administrativa de suporte (21/12/2026)

A consola Super Admin passa a bloquear operações dependentes de informação operacional incompleta: a atribuição/remoção de responsáveis fica desactivada quando a consulta de membros ou perfis da equipa falha; a resposta do backoffice fica desactivada quando a conversa não pode ser carregada; e o histórico de alterações apresenta uma falha explícita em vez de parecer vazio quando a consulta de eventos falha. As operações independentes permanecem disponíveis. Não houve alteração de RPCs, permissões ou esquema.

Não foram executados testes, não foi aplicada qualquer migration e não houve deploy. A validação transversal E2E continua pendente.

## 3.11. Fiabilidade do acompanhamento de suporte pelo utilizador (21/12/2026)

A área de suporte do utilizador passa a distinguir falha de carregamento de uma fila genuinamente vazia, apresentando avisos quando o histórico, mensagens ou eventos não podem ser carregados. A falha na consulta de empresas associadas também é comunicada sem impedir a abertura de um pedido sem empresa. Estados e prioridades são apresentados com rótulos em português, e os limites de assunto/mensagem são reflectidos nos campos de entrada. A implementação não altera as regras transaccionais existentes nem o modelo de acesso.

Não foram executados testes, não houve alteração de esquema, aplicação de migration ou deploy. A validação E2E continua pendente.

## 3.10. Transparência da atribuição de pedidos de serviço (21/12/2026)

O acompanhamento do solicitante passa a expor o estado da responsabilidade operacional: informa se o pedido já foi atribuído à equipa MozEmpresas e, quando existe atribuição, apresenta a data/hora registada no fuso de Maputo. A identificação pessoal do responsável não é exposta ao solicitante; o nome e a gestão da atribuição permanecem no backoffice Super Admin. A informação utiliza os campos de atribuição já existentes em `service_requests`, sem alteração de esquema ou políticas. O histórico de decisões e a evidência de entrega continuam disponíveis no mesmo percurso.

Não houve escrita em dados de produção, aplicação de migration, testes ou deploy. A validação transversal E2E permanece pendente.


## 3.13. Reconciliação dos bloqueadores críticos — evidência actualizada (21/12/2026)

### Estado do CI

A execução automática do workflow CI para o HEAD `0f9828c446d4dd5de2397f33231c4e8d2c38a144` terminou com 17 jobs bem-sucedidos e um job `validate` falhado. A causa observada foi uma asserção estática desactualizada em `tests/advertising-admin-boundary.test.ts`: o teste reconhecia apenas `if (!authorized)` e `if(!authorized)`, mas a página administrativa principal utiliza o guard mais restritivo `if (!authorized || !user)`. O código da página valida a autorização antes de criar o cliente de leitura privilegiado; a falha não demonstrou uma ausência de autorização, mas sim uma incompatibilidade do teste com a forma válida do guard. O teste foi actualizado para reconhecer ambas as formas. Não foi executado localmente; a confirmação depende do CI automático após o commit.

### Reconciliação read-only do Supabase

Foi confirmada a disponibilidade do projecto Supabase `zikjvjzbbfzrelbkaaci` (`ACTIVE_HEALTHY`, PostgreSQL 17.6.1). O ledger remoto contém 273 versões; o repositório contém 328 ficheiros SQL de migração. A comparação exacta por nome encontrou 228 nomes coincidentes, 100 nomes locais sem correspondência remota exacta e 43 nomes remotos sem ficheiro local com o mesmo nome.

Estes números **não equivalem a 100 migrações por aplicar nem a 43 migrações perdidas**. Existem migrações antigas, versões renomeadas, migrações consolidadas e diferenças de timestamp. A reconciliação deve ser feita por conteúdo e efeito no esquema, com atenção às versões recentes. Não executar replay, `db push`, reparação do ledger ou aplicação em produção com base apenas nestas contagens.

O ledger remoto contém `b9_marketplace_progress_state_machine` sob a versão `20261219100203`, enquanto o ficheiro local com o mesmo nome usa timestamp diferente. Os ficheiros locais `b8_partner_opportunity_save_rpc`, `b10_business_invitation_revocation` e `b11_restore_support_notification_privacy` não têm correspondência exacta por nome no ledger remoto e continuam sujeitos a reconciliação/release. A presença do ficheiro local não comprova aplicação em produção.

### Segurança — interpretação dos advisories

A leitura actual dos advisories reporta 20 tabelas com RLS activo e sem políticas: 16 no schema `public` e quatro no schema privado. Nas 16 tabelas públicas, a verificação directa confirmou que `anon` e `authenticated` não têm privilégios directos de SELECT, INSERT, UPDATE ou DELETE. Por isso, o aviso `rls_enabled_no_policy` não demonstra, isoladamente, exposição directa dessas tabelas.

O advisory também identifica 80 funções `SECURITY DEFINER` executáveis por `authenticated`. A amostra das funções administrativas consultadas inclui verificações internas de `auth.uid()` e de papel Super Admin activo. O advisory, por si só, não prova vulnerabilidade, mas a revisão individual de todas as funções e respectivos grants continua obrigatória antes de fechar o bloqueador de autorização. Não foram alteradas políticas, grants ou funções em produção.

### Decisão de segurança e release

Nenhuma migração foi aplicada, nenhum grant/RLS foi alterado e não houve deploy. A reconciliação do esquema permanece bloqueador de release; o trabalho de código independente pode continuar sem alterar o ambiente de produção.


## 3.14. Integridade da confirmação de compras de créditos (21/12/2026)

A revisão do RPC `admin_decide_credit_purchase` e da interface administrativa identificou que um pedido M-Pesa ainda pendente podia ser aprovado manualmente por um Super Admin, apesar de existir um fluxo próprio de callback de serviço que valida referência, valor, moeda e identificador de transacção e credita a carteira de forma atómica. Foi também confirmado que a interface só deve permitir aprovação manual de transferência bancária quando existe comprovativo.

Foi preparada uma migração `20261221100000_guard_credit_purchase_manual_settlement.sql` que bloqueia aprovação manual de pedidos M-Pesa, exige comprovativo para transferências bancárias e mantém a verificação de papel Super Admin e a transacção atómica existentes. A interface administrativa foi alinhada com estas regras: pedidos M-Pesa aguardam callback, métodos desconhecidos não podem ser aprovados e transferências sem comprovativo não apresentam acção de aprovação.

A migração está apenas no repositório. **Não foi aplicada em produção**, porque a reconciliação global do histórico de migrações ainda é um bloqueador. Até à aplicação desta migração, a protecção definitiva ao nível do RPC não está activa no ambiente remoto; a restrição visual da interface, por si só, não substitui a protecção na base de dados.


## 3.15. Confirmação de CI e estado de release financeiro (21/12/2026)

A execução automática do CI associada ao commit `4e3ebc7e7cde06e66f52e2b048592217aff32bd7` terminou com **18/18 jobs bem-sucedidos**, incluindo `validate`, `migration-hardening`, `partner-mpesa-lifecycle`, `advertising-lifecycle`, `advertising-activation-hardening`, `advertising-bank-transfer-lifecycle`, `private-media-rls` e `private-media-storage-http-e2e`. A execução anterior do commit `ce566af` também terminou com 18/18 jobs bem-sucedidos.

A leitura read-only do ledger remoto `supabase_migrations.schema_migrations` confirmou que a versão mais recente registada é `20261219100203` (`b9_marketplace_progress_state_machine`). A migration local `20261221100000_guard_credit_purchase_manual_settlement.sql` não consta do ledger. A definição remota de `admin_decide_credit_purchase` continua a permitir aprovação manual sem distinguir M-Pesa de transferência bancária; portanto, a protecção ao nível da base de dados ainda não está activa em produção. A alteração de interface em `main` reduz o risco operacional, mas não substitui a migration.

A revisão também confirmou que a recepção do callback C2B M-Pesa está explicitamente tratada como notificação não autenticada e de auditoria; o callback não liquida directamente o pagamento. O fluxo de liquidação deve continuar a exigir reconciliação por fonte autenticada ou verificação administrativa sustentada por evidência, sem assumir que a simples recepção do callback prova pagamento.

Não foram aplicadas migrations, alterados grants/RLS ou executados deploys. A aplicação da migration financeira permanece bloqueada até à reconciliação do histórico e autorização de release. A validação E2E transversal continua pendente.


## 3.16. Revisão dos RPCs de crédito e liquidação de publicidade (21/12/2026)

A execução CI do HEAD `74b436ab612ca96e8a7805458d55f6f3d9afdca3` terminou com **18/18 jobs bem-sucedidos**. A branch `main` permanece nesse commit.

A revisão read-only das definições e ACLs remotas dos RPCs de crédito e publicidade confirmou:

- `admin_adjust_credit_wallet` exige utilizador autenticado com papel `super_admin` activo, motivo validado, chave de idempotência, bloqueio transaccional e registo de ajuste ligado ao movimento da carteira.
- `admin_confirm_business_promotion_mpesa_payment` exige Super Admin, campanha pendente com método M-Pesa, valor exacto e referência não vazia; bloqueia confirmação duplicada por campanha e referência através de índices únicos. Contudo, **não consulta uma liquidação autenticada do operador nem exige um comprovativo anexado**: a confirmação é uma declaração administrativa auditada, não uma reconciliação automática do pagamento.
- `request_promotion_with_mpesa` valida a titularidade/permissão do utilizador sobre a empresa, produto pago activo, anúncio associado, datas, segmentação e capacidade, reservando a campanha como pendente. O RPC de compra com créditos disponível para utilizadores autenticados também valida empresa não arquivada, associação, produto e saldo, com bloqueio da carteira.
- Os RPCs administrativos consultados têm execução concedida a `authenticated`, `postgres` e `service_role`, sem concessão explícita a `PUBLIC`; a autorização efectiva depende das verificações internas de Super Admin. As funções de reconciliação automática consultadas estão limitadas a `postgres` e `service_role`.

**Conclusão de controlo:** não foi identificada uma falha de autorização que justifique alterar estes RPCs sem mais contexto. Permanece uma decisão de política operacional: se a confirmação administrativa manual de M-Pesa em publicidade deve continuar permitida mediante verificação externa documentada, ou se deve passar a depender exclusivamente de uma reconciliação autenticada. Não foi imposta uma regra nova nem bloqueado o fluxo, para evitar alterar unilateralmente um procedimento comercial possivelmente intencional.

A revisão não altera o estado de release: a migration de protecção das compras de créditos continua não aplicada em produção; a reconciliação de migrações permanece pendente; e os dados de produção consultados não permitem validar integridade financeira transaccional real, dado que as tabelas de carteiras, pagamentos financeiros e campanhas empresariais não apresentavam registos. Nenhuma escrita em produção, alteração de grants/RLS, migration ou deploy foi executado.


## 3.17. Preservação das regras de expiração na protecção de compras de créditos (21/12/2026)

A revisão comparativa entre a definição remota de `admin_decide_credit_purchase` e a migration local `20261221100000_guard_credit_purchase_manual_settlement.sql` identificou uma regressão potencial: a versão local substituía a verificação de expiração de 24 horas para transferências bancárias, embora essa regra já existisse na função remota. A migration foi corrigida para preservar a janela de 24 horas antes de avaliar o comprovativo e os restantes bloqueios de liquidação. A interface passou também a apresentar uma mensagem específica para o método de pagamento não suportado.

A alteração está apenas no repositório e aguarda CI. Não foi aplicada em produção. A função remota continua sem os novos bloqueios M-Pesa/comprovativo até existir reconciliação de migrations e autorização de release.


## 3.18. Revisão individual de overloads do RPC de compra de publicidade (21/12/2026)

A leitura agregada anterior dos privilégios por nome de função podia confundir overloads com assinaturas distintas. A consulta individual de `pg_proc.proacl` confirmou que o overload legado de cinco argumentos de `purchase_promotion_with_credits` tem execução concedida apenas a `postgres` e `service_role`; **não** tem execução concedida a `authenticated`. O overload de sete argumentos, que contém as validações mais recentes, tem execução concedida a `authenticated`, `postgres` e `service_role`.

Assim, não se confirma exposição directa do overload legado aos utilizadores autenticados. Não foi alterado nem revogado. A revisão do seu eventual uso por processos internos com `service_role` fica pendente de rastreio dos chamadores, para evitar quebrar integrações legítimas. A distinção entre overloads foi registada para corrigir a leitura agregada de ACLs por nome.


## 3.19. Protecção da liquidação bancária de publicidade de parceiros (21/12/2026)

A revisão da função remota `admin_confirm_partner_bank_transfer` revelou que a ordem de pagamento era validada por método, estado, referência à ordem financeira e valor, mas a função não exigia que o comprovativo privado associado à ordem existisse em Storage. Isso permitia confirmar administrativamente uma transferência sem evidência documental submetida pelo parceiro.

Foi criada a migration `20261221120000_b6_require_partner_bank_transfer_proof.sql`. A migration preserva a função existente e acrescenta uma verificação transaccional: `proof_path` tem de estar preenchido e o objecto correspondente tem de existir no bucket privado `partner-payment-proofs`. Caso contrário, a confirmação é bloqueada com `BANK_TRANSFER_PROOF_REQUIRED`. A migration verifica a unicidade do ponto de inserção antes de reescrever a definição, falhando de forma fechada se a definição remota divergir. Os privilégios de execução são explicitamente preservados para `authenticated`, sem concessão a `PUBLIC` ou `anon`.

Foi acrescentada cobertura estática em `tests/partner-payment-proof.test.ts`. A migration não foi aplicada em produção; CI ainda por confirmar. O comprovativo continua a ser evidência de pagamento, não liquidação: a confirmação depende da decisão autenticada de Super Admin.


## 3.20. Isolamento de comprovativos entre tentativas de pagamento (21/12/2026)

A análise do fluxo de reemissão revelou que `admin_issue_partner_ad_payment(uuid,text,numeric)` reutiliza a ordem de campanha quando uma tentativa anterior está em `FAILED`. A actualização substituía os identificadores financeiros e a referência de pagamento, mas mantinha os campos do comprovativo bancário anterior. Uma evidência submetida para uma tentativa falhada poderia, assim, permanecer associada à nova tentativa e satisfazer indevidamente a validação de comprovativo.

Foi criada a migration `20261221130000_b6_clear_stale_partner_payment_proof.sql`, que limpa atomicamente os cinco campos de evidência (caminho, data, utilizador, MIME e dimensão) quando a ordem é reutilizada. A migration falha de forma fechada se o ponto de inserção da definição remota não corresponder exactamente ao esperado. Foi acrescentada cobertura estática em `tests/partner-payment-proof.test.ts`.

A protecção de comprovativo antes da confirmação bancária e a limpeza de evidência na reemissão são alterações preparadas no repositório. Nenhuma migration foi aplicada à base de dados de produção. O CI da migration B6.3 teve uma falha de inicialização do ambiente no job `advertising-lifecycle`; os restantes jobs desse run, incluindo `advertising-bank-transfer-lifecycle`, passaram. A migration B6.4 ainda aguarda CI.


## 3.21. Prevenção de colisão de referências de reembolso de parceiros (21/12/2026)

A função `admin_cancel_partner_ad_campaign` já impedia que a referência externa de reembolso fosse igual à referência de cobrança ou à transacção do próprio pagamento. Porém, não verificava se a referência tinha sido utilizada noutro registo de `financial_payments`. Isso criava ambiguidade na reconciliação entre cobranças e estornos.

Foi criada a migration `20261221140000_b6_guard_partner_refund_reference_collision.sql`, que acrescenta a verificação contra os campos `reference` e `provider_transaction_id` de todos os pagamentos financeiros antes de registar o ajuste. A protecção mantém a validação de Super Admin e falha de forma fechada se a definição remota não corresponder ao ponto de inserção esperado. Foi acrescentada cobertura estática em `tests/partner-payment-proof.test.ts`.

A verificação é feita transaccionalmente no procedimento de cancelamento; não constitui uma restrição de unicidade global entre tabelas para escritores independentes concorrentes. A unicidade continua também protegida pelas constraints existentes nas tabelas de ordens e ajustes. A migration não foi aplicada em produção.


## 3.22. Reconciliação do pagamento original antes do estorno (21/12/2026)

A revisão da função de cancelamento revelou que a ordem da campanha tinha de estar `PAID`, mas a função não reconciliava explicitamente o registo de `financial_payments` associado antes de criar o ajuste. Isso deixava a operação dependente da consistência histórica entre a ordem e o pagamento, sem validar no próprio acto de estorno o estado, método, entidade parceira e montante do pagamento original.

Foi criada a migration `20261221150000_b6_reconcile_payment_before_partner_refund.sql`. Antes de qualquer estorno, a função bloqueia a linha do pagamento original e exige estado `CONFIRMED`, método igual ao da ordem, `partner_account_id` igual à conta da ordem e montante igual ao montante da ordem. Divergências bloqueiam a operação com `CAMPAIGN_PAYMENT_NOT_CONFIRMED`. A migration verifica os dois pontos de inserção e falha de forma fechada se a definição remota divergir.

Foi acrescentada cobertura estática em `tests/partner-payment-proof.test.ts`. Esta validação não executa o reembolso externo: confirma apenas que o registo financeiro original é elegível e consistente antes de se registar o ajuste administrativo. A migration não foi aplicada em produção.

## 3.23. Idempotência do movimento de estorno no ledger de créditos (21/12/2026)

A função de cancelamento já bloqueia uma segunda operação sobre a mesma campanha através do registo único em `partner_ad_payment_adjustments` e do bloqueio da campanha/ordem. A auditoria identificou, contudo, que `credit_transactions` não tinha uma restrição própria para impedir dois movimentos `REFUND` com a mesma referência `PARTNER_AD_CAMPAIGN`, caso outro caminho de escrita viesse a ser introduzido.

Foi criada a migration `20261221160000_b6_partner_refund_ledger_idempotency.sql`, que verifica previamente a existência de duplicados e cria um índice único parcial sobre `(reference_type, reference_id)` para estornos de campanhas de parceiros. Se houver duplicados, a migration aborta de forma explícita, sem escolher ou apagar movimentos automaticamente. Foi acrescentada cobertura estática em `tests/partner-payment-proof.test.ts`.

A consulta read-only à base activa encontrou zero carteiras, zero movimentos de estorno deste tipo, zero duplicados e zero divergências entre saldos e ledger. Este resultado é estruturalmente inconclusivo por ausência de dados operacionais: não demonstra reconciliação com transacções reais. A migration não foi aplicada em produção.

## 3.24. Reconciliação da origem dos estornos de créditos (21/12/2026)

A auditoria transversal dos processos que alteram carteiras identificou que os três fluxos actuais de estorno de créditos — campanhas de parceiros, serviços da plataforma e promoções empresariais — actualizam o saldo e inserem um movimento `REFUND`, mas não tinham uma salvaguarda comum no próprio ledger que exigisse a existência do consumo original correspondente.

Foi criada a migration `20261221170000_b6_credit_refund_source_reconciliation.sql`. O trigger `guard_credit_refund_source` exige, para os três tipos de referência actualmente suportados, um movimento original `CONSUMPTION` com a mesma referência de origem, a mesma carteira e exactamente o valor de créditos a estornar. A linha de consumo é bloqueada em leitura durante a validação. Referências de estorno não reconhecidas são recusadas, em vez de serem aceites sem reconciliação.

A migration acrescenta ainda índices únicos parciais para impedir mais de um estorno por operação de serviço ou promoção; o estorno de campanha de parceiro permanece protegido pelo índice B6.7. Duplicados históricos fazem a migration abortar sem correcção destrutiva. Foi acrescentada cobertura estática em `tests/partner-payment-proof.test.ts`.

A consulta de produção não encontrou movimentos de créditos nem carteiras, pelo que não foi possível testar reconciliação com dados reais. A migration não foi aplicada em produção. A validação CI desta nova intervenção está pendente.

## 3.25. Ledger de créditos imutável e append-only (21/12/2026)

A revisão das permissões da tabela `credit_transactions` encontrou acesso `UPDATE`, `DELETE` e `TRUNCATE` concedido a `service_role`. Embora as funções de negócio inspeccionadas registem movimentos por inserção, estas permissões permitiam alterar ou apagar histórico financeiro fora dos fluxos transaccionais previstos.

Foi criada a migration `20261221180000_b6_credit_ledger_append_only.sql`. A migration acrescenta um trigger que rejeita qualquer actualização ou remoção de movimentos com `CREDIT_LEDGER_IMMUTABLE` e revoga de `service_role` as permissões de actualização, remoção e truncagem. As operações legítimas de aquisição, consumo, estorno e ajuste continuam a inserir movimentos; os procedimentos privilegiados continuam responsáveis por actualizar o saldo da carteira na mesma transacção.

Foi acrescentada cobertura estática em `tests/partner-payment-proof.test.ts`. A migration não foi aplicada em produção. A protecção deve ser validada em CI e, na fase de release autorizada, reconciliada com eventuais integrações que usem directamente a chave de serviço.

## 3.26. Alteração de saldos de carteiras apenas por RPC transaccional (21/12/2026)

A auditoria das permissões identificou que `service_role` tinha privilégios directos de inserção, actualização, remoção e truncagem em `business_credit_wallets`. Esses privilégios permitiam alterar saldos sem executar os procedimentos que actualizam simultaneamente o ledger.

Foi criada a migration `20261221190000_b6_wallet_balance_rpc_only.sql`, que revoga de `service_role` os privilégios directos de inserção, actualização, remoção e truncagem da tabela de carteiras. Os procedimentos `SECURITY DEFINER` existentes continuam a executar com os privilégios do respectivo proprietário e permanecem como via transaccional de aquisição, consumo, estorno e ajuste.

Foi acrescentada cobertura estática em `tests/partner-payment-proof.test.ts`. A migration não foi aplicada em produção. Antes do release, as integrações que eventualmente escrevam directamente em `business_credit_wallets` através da chave de serviço devem ser convertidas para os RPCs correspondentes; não foi identificada uma dependência directa no levantamento das funções SQL, mas a pesquisa do código da aplicação não foi conclusiva.


## 3.27. Correspondência obrigatória entre método do pedido e liquidação M-Pesa (21/12/2026)

A reconciliação do fluxo de aquisição identificou que `confirm_mpesa_credit_purchase` validava a referência, o montante, a moeda e a unicidade da transacção do prestador, mas não exigia que o pedido tivesse sido criado com o método `MPESA`. Assim, uma transacção M-Pesa com referência válida poderia, em determinadas condições, liquidar um pedido que aguardava transferência bancária.

Foi criada a migration `20261221200000_b6_credit_purchase_payment_method_guard.sql`. A função mantém o bloqueio transaccional do pedido e passa a recusar qualquer liquidação quando `payment_method` não for exactamente `MPESA`, com `CREDIT_PURCHASE_PAYMENT_METHOD_MISMATCH`. A migration valida a âncora da definição remota antes de a reescrever e preserva a execução exclusiva por `service_role`.

Foi acrescentado o teste estático `tests/credit-purchase-settlement-guard.test.ts`. A auditoria read-only confirmou que a função remota actual ainda não contém esta condição e que as tabelas de pedidos, eventos, movimentos e carteiras estão vazias. Por isso, a consistência transaccional real continua sem dados operacionais para validação. A migration foi apenas adicionada ao repositório; não foi aplicada em produção.

A auditoria também confirmou uma separação que permanece por fechar: o Edge Function `mpesa-c2b-callback` actualmente reconcilia notificações contra `financial_payments`, enquanto o fluxo de compra de créditos usa `credit_purchase_requests` e a RPC `confirm_mpesa_credit_purchase`. Não foi encontrado, no conjunto de funções Edge existente, um encaminhamento directo entre o callback recebido e a RPC de aquisição de créditos. Antes de declarar o ciclo M-Pesa de créditos como E2E, é necessário definir e implementar a correlação do callback, a validação de montante/moeda/identidade do comerciante e o processamento idempotente do evento sem misturar os registos de pagamentos genéricos.


## 3.28. Ciclo C2B de aquisição de créditos — iniciação, callback auditável e liquidação autenticada (21/12/2026)

A auditoria E2E confirmou que o formulário anterior apenas criava um pedido `PAYMENT_PENDING` e uma referência: não iniciava a cobrança C2B nem recolhia o MSISDN. O callback existente também não encaminhava notificações para `credit_purchase_requests`. A lacuna foi corrigida no código versionado através da intervenção B6.12.

Foi criada a migration `20261221210000_b6_mpesa_credit_purchase_end_to_end.sql`, que acrescenta estado e metadados de iniciação/consulta ao pedido e três RPCs restritos a `service_role`: `begin_mpesa_credit_purchase` reserva atomicamente a única tentativa; `finish_mpesa_credit_purchase_initiation` regista resultado aceite, rejeitado ou incerto; `reconcile_mpesa_credit_purchase` valida a referência e o resultado autenticado e, apenas para `INS-0 + Completed + TransactionID`, chama a operação transaccional existente `confirm_mpesa_credit_purchase`. A mesma operação trata estados terminais Cancelled/Expired sem creditar a carteira.

Foi criado o Edge Function `mpesa-credit-purchase`, com JWT obrigatório, verificação do utilizador e da sua permissão sobre a empresa, leitura de credenciais exclusivamente através do RPC de runtime e validação do RSA antes de reservar a tentativa. A iniciação envia o montante persistido no pedido, o MSISDN validado, a referência única e o shortcode configurado. Um resultado incerto nunca provoca repetição automática; o utilizador deve consultar o estado. O fluxo está deliberadamente limitado ao Sandbox até existir validação formal do ambiente de produção.

O Edge Function `mpesa-c2b-callback` passou a correlacionar também pedidos de créditos, exigindo referência, estado elegível e correspondência exacta do ConversationID. A notificação continua a ser apenas evidência de recepção: não chama a RPC de liquidação e não altera saldos. A consulta autenticada ao Query Transaction Status confirma a referência exacta; quando a resposta não inclui TransactionID, só é usado o identificador recebido no callback depois de a consulta autenticada o validar. Divergências entre os identificadores são recusadas.

A interface de compra passou a recolher o MSISDN e a iniciar a cobrança; o histórico permite iniciar uma tentativa ainda não reservada ou consultar o estado de uma tentativa aceite/incerta. A área Super Admin apresenta o estado C2B do pedido e dispõe de uma listagem segura de notificações recebidas através de `admin_list_mpesa_credit_gateway_callbacks`, sem expor a tabela privada.

Foi acrescentado o teste estático `tests/credit-purchase-mpesa-e2e.test.ts`. A intervenção está apenas no repositório `main`: migration e Edge Function não foram aplicados/publicados em Supabase, não foram efectuadas cobranças Sandbox ou reais, e não houve deploy Vercel. A activação depende da aplicação ordenada das migrations B6.7–B6.12, validação das permissões e configuração Sandbox, bem como da confirmação do modelo de callback/porta HTTPS permitido pelo operador. Sem esse release e um teste Sandbox real, o ciclo não pode ser declarado operacional nem o fecho global recalculado.


#### Ajuste de concorrência do callback C2B (21/12/2026)

A revisão E2E identificou uma condição de corrida: uma notificação pode chegar antes de a resposta da iniciação C2B ter persistido o ConversationID no pedido. O callback agora conserva o evento como evidência não confiável mesmo quando esse identificador ainda não está disponível. Se já existir ConversationID e houver divergência, o evento não é associado ao pedido. A reconciliação posterior só usa o TransactionID recebido no callback quando o ConversationID coincide exactamente com o pedido e a consulta autenticada ao operador confirma a ThirdPartyReference. Assim, não se perde uma notificação antecipada nem se transforma a notificação em prova de pagamento.


#### Recuperação de callback quando a iniciação C2B termina com resultado incerto (21/12/2026)

Foi fechada uma condição residual de recuperação: se a chamada C2B terminar em timeout e o ConversationID não tiver sido persistido, uma notificação recebida antecipadamente pode ainda fornecer um TransactionID candidato e o ConversationID associado. A reconciliação usa esse TransactionID como referência de consulta apenas para a mesma ThirdPartyReference; quando a resposta autenticada do operador inclui ConversationID, este tem de coincidir com o identificador candidato. A notificação continua sem autoridade para creditar a carteira.


#### Bloqueio de novas cobranças para empresas arquivadas (21/12/2026)

A autorização do Edge Function C2B e a RPC de reserva verificam agora que a empresa não está arquivada. A regra impede novas cobranças para empresas arquivadas, sem bloquear a reconciliação e liquidação de uma cobrança que já tenha sido aceite antes do arquivamento.


## 3.29. Fecho E2E transversal — evidência automatizada e limites de release (21/12/2026)

A execução CI do commit `08ddd61e302df046e2cf308b45d7eb0753f642b3` (run `50786620259`) terminou com sucesso em todos os 18 jobs. Foram aprovados os testes automatizados de validação, tipagem, lint, compilação, hardening de compras para empresas arquivadas, governação empresarial, publicidade, ciclo de vida de pagamentos de parceiros, migrações, RLS e teste HTTP E2E de armazenamento privado. A correcção das asserções do teste de reconciliação C2B foi incluída neste commit e a suite correspondente passou no CI.

Este resultado fecha o marco de validação automatizada do código versionado, não equivale a uma execução E2E operacional de todos os percursos com utilizadores, base de dados e prestadores externos. Permanecem explicitamente fora da evidência deste CI: aplicação das migrations B6.7–B6.12 no Supabase activo; execução das RPCs contra schema actualizado; cobrança M-Pesa Sandbox; confirmação independente do montante efectivamente debitado; validação da porta e autenticação do callback com a Vodafone; e reconciliação de movimentos reais entre pedido, evento, ledger e carteira. Os dados remotos anteriormente consultados estavam vazios, pelo que não permitem provar consistência transaccional com operações reais.

A reconciliação do histórico de migrations, a pesquisa completa de escritas directas em `business_credit_wallets` e `credit_transactions`, a revisão final de grants/RLS e a confirmação documental do contrato de callback/valor pelo operador continuam gates obrigatórios. Não foram aplicadas migrations, alterados grants/RLS, publicadas Edge Functions, realizadas cobranças ou executado deploy Vercel nesta intervenção. A validação operacional E2E e a prontidão de produção permanecem abertas; não se declara o produto integralmente fechado nem se altera o fecho global provisório de 89%.

## 3.30. Auditoria de compatibilidade — carteira e ledger de créditos (21/12/2026)

Foi inspeccionada a utilização da carteira e do ledger nos percursos de créditos identificados na aplicação. Os ecrãs Super Admin e empresarial consultam `business_credit_wallets` e `credit_transactions` através de operações `SELECT`; não foi identificada escrita directa nessas tabelas nesses pontos de leitura. O ajuste administrativo é encaminhado por `supabase.rpc("admin_adjust_credit_wallet")`, não por mutação directa do cliente Supabase.

A RPC `admin_adjust_credit_wallet` é `SECURITY DEFINER`, valida o Super Admin, usa bloqueio da carteira, idempotência, registo de evento de auditoria e inserção de movimento em `credit_transactions`, antes de actualizar o saldo. Por isso, a revogação de INSERT/UPDATE/DELETE/TRUNCATE directo de `service_role` em `business_credit_wallets` não retira os privilégios do proprietário da função. A migration append-only bloqueia UPDATE/DELETE no ledger, mas mantém INSERT disponível para os fluxos transaccionais existentes.

Foi criado `tests/credit-wallet-write-boundaries.test.ts` para proteger estas condições: revogação de escrita directa da carteira, trigger append-only sem bloquear novas entradas, preservação da RPC administrativa e leitura dos dois ecrãs sem mutações directas.

Âmbito e limite da auditoria: esta verificação cobre os pontos de acesso e funções identificados na intervenção e acrescenta uma regressão automatizada direccionada; não equivale a uma prova exaustiva de todos os módulos, funções SQL históricas e Edge Functions. A confirmação integral exige executar a suite contra a árvore completa de migrations num PostgreSQL isolado e reconciliar o histórico remoto antes de qualquer aplicação. Não foram alterados grants/RLS remotos, não foram aplicadas migrations em produção e não houve deploy.

#### Auditoria alargada dos RPCs financeiros (21/12/2026)

A leitura das migrations que contêm operações sobre `business_credit_wallets` e `credit_transactions` identificou os seguintes percursos de escrita transaccional: decisão de compra de créditos, confirmação autenticada de pagamento, compra de serviços com créditos, cancelamento/estorno de ordens de serviço, cancelamento/estorno de campanhas de parceiros, cancelamento/estorno de promoções empresariais e ajuste administrativo da carteira. As funções correspondentes foram inspeccionadas e estão definidas como `SECURITY DEFINER`, mantendo a escrita sob os privilégios do proprietário da função, em vez de depender de grants directos de escrita para `service_role`.

A reconciliação C2B B6.12 é ainda mais restrita: `reconcile_mpesa_credit_purchase` tem execução atribuída a `service_role` e revogada de `public`, `anon` e `authenticated`. A confirmação de pagamento continua a passar pela RPC de liquidação protegida, e não por escrita directa na carteira ou no ledger.

O teste `credit-wallet-write-boundaries.test.ts` foi alargado para verificar a presença de `SECURITY DEFINER` nos sete RPCs financeiros de escrita e a fronteira de execução service-role-only da reconciliação C2B. Esta é uma verificação estática de definições versionadas; não substitui execução de integração contra PostgreSQL nem a inspecção exaustiva do catálogo de funções já instalado no Supabase remoto.

A execução CI do commit `88f3d373125a616ac001e8495b0d2ab977407977` terminou com 17/18 jobs aprovados. O único job falhado foi `private-media-rls`: falhou na inicialização do contentor PostgreSQL, antes do checkout e dos testes, porque o registo devolveu `Data limit exceeded` ao descarregar `postgres:16`. O job `validate` e os restantes 16 jobs concluíram com sucesso. Trata-se de falha de infraestrutura, mas o workflow global permanece com conclusão `failure`; não é reportado como CI integralmente aprovado.


## 3.31. Reauditoria read-only de privilégios Supabase e validação do bloco B6 (21/12/2026)

A nova execução CI associada ao commit `fd6bfe927691ef15ed3d42d531d4d959a47731e1` terminou com **18/18 jobs aprovados**. O teste de fronteiras da carteira foi corrigido para incluir a migration que define `admin_adjust_credit_wallet`; a falha anterior era uma lacuna no conjunto de ficheiros inspeccionados pelo teste, não uma falha demonstrada na RPC.

Foi repetida a auditoria read-only do projecto Supabase activo. O catálogo actual apresenta 136 funções `SECURITY DEFINER` no schema `public` e cinco no schema `private`; todas as 141 têm `search_path` configurado na própria função. Nenhuma das funções `SECURITY DEFINER` consultadas é executável por `anon`. O advisory de 80 funções executáveis por `authenticated` foi classificado por inspecção das definições:

- As 46 funções com prefixo `admin_` contêm sinal explícito de verificação Super Admin (`is_super_admin` ou verificação equivalente do papel activo).
- As cinco funções de leitura do portal Parceiro que não incluem directamente `auth.uid()` usam `current_partner_account_id()`; esta função limita a conta ao utilizador autenticado, perfil activo, membership activo, conta activa e exactamente uma associação elegível.
- As restantes funções do conjunto incluem verificação directa de identidade `auth.uid()` na definição.
- Esta classificação explica o advisory, mas não substitui testes negativos individuais de autorização para cada RPC. O aviso do linter permanece tecnicamente presente porque o papel `authenticated` conserva EXECUTE nas funções intencionalmente expostas.

A reavaliação dos avisos RLS confirmou 20 tabelas com RLS activo e sem políticas. Para todas as 20, `anon` e `authenticated` não têm privilégios directos de SELECT, INSERT, UPDATE ou DELETE. A tabela `private.partner_access_grants` também não tem RLS activo, mas a ACL observada concede acesso apenas a `postgres`; não há privilégios directos para `anon` ou `authenticated`. Estes avisos não demonstram exposição directa pelas tabelas, embora devam continuar documentados e sujeitos à regra de menor privilégio.

Foi ainda identificado um aviso independente de configuração Auth: a protecção contra palavras-passe comprometidas está desactivada. É uma definição de segurança do projecto, não uma falha corrigível por migration SQL; permanece pendente de decisão e alteração controlada nas definições Auth.

O projecto remoto está `ACTIVE_HEALTHY`, PostgreSQL 17.6.1. A leitura do histórico remoto mantém a versão mais recente em `20261219100203` (`b9_marketplace_progress_state_machine`). As migrations B6.7–B6.12 continuam ausentes do histórico remoto e não foram aplicadas. A divergência entre nomes/timestamps locais e versões remotas impede tratar a diferença de contagens como lista directa de migrations por aplicar; é necessária reconciliação por conteúdo e efeito no esquema antes de qualquer release.

**Resultado desta reauditoria:** o bloco de triagem dos advisories de funções `SECURITY DEFINER` e tabelas RLS sem políticas fica classificado, sem evidência de execução anónima ou privilégio directo de tabela para utilizadores finais. Não se revogaram privilégios nem se alteraram RLS, Auth, dados, migrations ou funções remotas. Permanecem abertos: testes negativos individuais de autorização, protecção de palavras-passe comprometidas, reconciliação do histórico de migrations, análise integral de writes directos no código/Edge Functions e validação Sandbox do ciclo de créditos.


## 3.32. Confirmação do bloqueio de release financeiro e estado real do schema (21/12/2026)

A verificação foi repetida directamente no catálogo PostgreSQL remoto, em modo exclusivamente read-only. Confirmou-se que as estruturas B6.7–B6.12 ainda não existem no ambiente activo: não existem a função de validação da origem dos estornos, o trigger/função append-only, as RPCs `begin_mpesa_credit_purchase`, `finish_mpesa_credit_purchase_initiation` e `reconcile_mpesa_credit_purchase`, a RPC de auditoria dos callbacks, as colunas de estado C2B, nem os índices de idempotência dos estornos abrangidos.

A ACL remota continua a permitir a `service_role` inserir/actualizar directamente `business_credit_wallets` e actualizar `credit_transactions`. Isto confirma que as protecções B6.9 e B6.10 preparadas no repositório ainda não estão activas em produção; não se deve assumir que a carteira e o ledger já estão protegidos contra mutações directas da chave de serviço.

As tabelas remotas `credit_purchase_requests`, `credit_payment_events`, `credit_transactions`, `business_credit_wallets`, `financial_payments`, `partner_ad_payment_orders`, `partner_ad_campaigns` e `business_promotions` estão actualmente vazias. Não há movimentos reais que permitam provar a reconciliação operacional; a ausência de registos também significa que os índices de unicidade podem ser avaliados sem duplicados conhecidos, mas não substitui a validação antes da aplicação.

A comparação por nome-base entre os ficheiros locais e o histórico remoto encontrou 228 nomes coincidentes em 339 ficheiros locais; 111 ficheiros locais e 45 entradas remotas não têm correspondência exacta pelo nome-base. Esta diferença inclui migrações antigas consolidadas, renomeadas ou com timestamp alterado e não constitui uma lista de migrações por aplicar. A versão remota mais recente continua a ser `20261219100203` (`b9_marketplace_progress_state_machine`). A reconciliação tem de comparar SQL e efeitos reais no catálogo, não apenas nomes ou timestamps.

Na pesquisa direccionada dos percursos de carteira/créditos, os dois ecrãs que consultam `business_credit_wallets` e `credit_transactions` usam apenas `SELECT`; o ajuste administrativo chama a RPC auditada. Não foi encontrada escrita directa nesses ecrãs nem nas funções de administração financeira inspeccionadas. Esta verificação permanece direccionada e não é apresentada como prova exaustiva de todos os ficheiros da aplicação e Edge Functions.

**Próximo bloco crítico identificado:** preparar e concluir a reconciliação de migrations por dependência/efeito, com prioridade ao conjunto B6.7–B6.12 e aos bloqueios B6 de transferências/estornos de parceiros. Só depois será possível propor uma sequência de release segura. Não executar `db push`, replay, reparação do histórico, migrations, grants/RLS ou publicação de Edge Functions sem autorização explícita. Nenhuma escrita remota ou deploy foi realizado nesta reauditoria.


## 3.33. Reconciliação prévia do bloco B6 de comprovativos e estornos de parceiros (21/12/2026)

A leitura read-only do schema activo confirmou que o primeiro pré-requisito deste bloco ainda não está instalado: `partner_ad_payment_orders` não contém `proof_path`, `proof_submitted_at`, `proof_submitted_by`, `proof_mime_type` ou `proof_size_bytes`; o bucket privado `partner-payment-proofs` e as três políticas Storage de upload, leitura e eliminação de órfãos também não existem. A migration local `20261221105000_b6_partner_bank_transfer_proof_upload.sql` cria precisamente esses elementos e deve anteceder as protecções seguintes de comprovativo.

Foram comparadas directamente com as definições remotas as âncoras SQL que as migrations B6.3–B6.6 usam para reescrever as RPCs de confirmação, emissão e cancelamento de pagamentos de parceiros. Todas as cinco âncoras esperadas foram encontradas exactamente no texto actual das funções remotas. Isto reduz o risco de falha por divergência de texto na aplicação dessas migrations, mas não equivale a executar as migrations nem prova a sua compatibilidade integral com todos os objectos dependentes.

A RPC remota `admin_decide_credit_purchase` foi comparada com a definição local da migration `20261221100000_guard_credit_purchase_manual_settlement.sql`. A versão remota preserva a janela de 24 horas para transferência bancária; a versão local mantém essa regra e acrescenta bloqueio de aprovação manual M-Pesa, exigência de `proof_path` para transferência e recusa de métodos não suportados. O campo `credit_purchase_requests.proof_path` já existe no schema remoto, pelo que esta migration não depende do novo bucket de comprovativos de campanhas de parceiros.

**Sequência técnica identificada para o bloco financeiro B6:** migration de comprovativos privados de campanhas (`20261221105000`); protecção de liquidação manual de compras de créditos (`20261221100000`); guards de comprovativo e estorno de parceiros (`20261221120000` a `20261221150000`); idempotência/origem dos estornos (`20261221160000` e `20261221170000`); imutabilidade do ledger e saldo apenas por RPC (`20261221180000` e `20261221190000`); correspondência do método de pagamento e fluxo C2B de créditos (`20261221200000` e `20261221210000`). Esta é uma sequência preliminar por dependência funcional; antes de release, cada migration deve ser comparada com o histórico remoto e executada numa base isolada com a mesma versão de schema.

Não foram criados buckets, políticas, colunas, funções, índices ou triggers no projecto remoto. O bloco continua pendente de reconciliação completa e autorização explícita para qualquer aplicação.


## 3.34. Execução integrada do bloco de comprovativos e integridade financeira (21/12/2026)

O bloco foi avançado com testes de integração PostgreSQL reais no CI, mantendo produção em modo read-only.

**Comprovativos, estornos, ledger e carteira — aprovados em PostgreSQL isolado.** As execuções CI `50791144461` (commit `e2ec3a05b349f73ed9951d93e58cf61bc60cc470`) e `50791374283` (commit `ab0278ac161a55e7af64e3dd77899469050a3c62`) concluíram 21/21 jobs sem falhas. Os jobs financeiros específicos passaram:

1. `partner-payment-proof-storage`: aplica B6.2 e B6.13; verifica bucket privado, metadados, associação activa, método bancário, estado pendente, tipo e dimensão do ficheiro, rejeição de pedidos inelegíveis e segundo objecto Storage para a mesma ordem.
2. `partner-refund-guards`: aplica B6.3–B6.6 sobre definições-base de RPCs e verifica os guards de comprovativo, limpeza de tentativa anterior, colisão de referências e reconciliação do pagamento confirmado; valida privilégios `anon`/`authenticated`.
3. `credit-ledger-integrity`: aplica B6.7–B6.10 e prova idempotência dos estornos, correspondência com consumo original, imutabilidade do ledger, bloqueio de escritas directas da `service_role` na carteira e manutenção da escrita por RPC `SECURITY DEFINER`.

**Compra de créditos — E2E SQL aprovado.** O job `credit-purchase-settlement-e2e` concluiu com sucesso na execução `50792307447` (commit `21ab09ffff91e9e7650b1b55747a91b9877cb366`). O teste aplica B6.11 e B6.12 num PostgreSQL isolado e cobre reserva atómica, bloqueio de iniciações repetidas, rejeição de métodos incompatíveis, persistência do resultado de iniciação, liquidação apenas após `INS-0 + Completed + TransactionID`, idempotência, estados Cancelled/Expired sem crédito, ausência de liquidação em resultados não confirmados e visibilidade de callbacks apenas para Super Admin e referências de compras M-Pesa. Inclui também os controlos B6.10: aprovação manual M-Pesa recusada; transferência bancária sem comprovativo, expirada ou com método não suportado recusada; transferência elegível com comprovativo aprovada e registada no ledger.
A validação foi reforçada depois: a migration `20261221100000_guard_credit_purchase_manual_settlement.sql` agora exige não só `proof_path`, mas também o objecto correspondente no bucket privado `payment-proofs` no momento da aprovação. O teste cria um pedido com caminho mas sem objecto e confirma a recusa; depois cria o objecto real de teste e confirma a aprovação e o lançamento único. O job `credit-purchase-settlement-e2e` passou na execução `50794082737` (commit `9067f02236a33235ae46347740a9a20ff87d1322`), e o workflow completo concluiu 22/22 jobs com sucesso.

Foi identificada e corrigida uma lacuna adicional na política Storage: a regra anterior não impedia, isoladamente, vários objectos órfãos associados à mesma ordem por chamadas directas à API Storage antes da gravação do metadado. A migration `20261221220000_b6_partner_proof_single_upload_guard.sql` cria `public.can_upload_partner_payment_proof(text)`, verifica a associação activa antes de adquirir o advisory transaction lock, repete a validação da ordem após a serialização e recusa um segundo objecto já existente. A rota da aplicação mantém a gravação condicional do metadado e a remoção do objecto que perde uma corrida concorrente.

Foram acrescentadas asserções adicionais para chamar directamente `confirm_mpesa_credit_purchase` sobre uma ordem de transferência bancária, confirmando que B6.11 recusa a liquidação mesmo fora do fluxo `begin_mpesa_credit_purchase`. Foram também reforçadas as verificações dos efeitos da aprovação bancária e da recusa de consulta de callbacks por não-Super Admin. As execuções `50792307447` e `50792499449` concluíram 22/22 jobs com sucesso; a segunda inclui os efeitos da aprovação bancária e o bloqueio de não-Super Admin. Na execução `50792584373`, o job E2E que inclui a chamada directa da RPC de confirmação passou; a conclusão dos restantes jobs ainda estava em curso na última consulta.

**Reconciliação read-only de produção (21/12/2026):** a consulta ao catálogo confirmou que continuam ausentes `partner_ad_payment_orders.proof_path`, `credit_purchase_requests.mpesa_attempt_state`, `can_upload_partner_payment_proof(text)`, `guard_credit_refund_source()`, as três RPCs B6.12 e `admin_list_mpesa_credit_gateway_callbacks(integer)`. Confirmou também que a `service_role` ainda possui INSERT/UPDATE directos em `business_credit_wallets` e UPDATE/DELETE em `credit_transactions`. Isto confirma que B6.2–B6.13 ainda não foram aplicadas em produção e que as protecções demonstradas no CI ainda não estão activas no ambiente remoto.

A comparação de nomes/timestamps de migrations não foi usada como prova isolada de pendência: existem migrations locais consolidadas ou registadas remotamente com timestamp/nome-base diferente. A reconciliação de release deve continuar a comparar efeitos reais no catálogo e definições SQL, migration a migration, antes de qualquer replay ou alteração do histórico.

**Limites do fecho:** os testes SQL não substituem a validação do fluxo com o gateway M-Pesa Sandbox real. A confirmação independente do montante liquidado continua dependente de validação do campo/endpoint oficial com o fornecedor. As migrations B6.2–B6.13 não foram aplicadas no Supabase de produção; não houve alteração remota de dados, grants/RLS, configuração Auth ou publicação de Edge Functions. Nenhum deploy Vercel foi realizado.

## 3.35. Reconciliação do histórico de migrations e preflight de produção (21/12/2026)

Foi criado `scripts/ops/b6-production-preflight.sql`, um conjunto de consultas exclusivamente `SELECT` para verificar, antes de qualquer release, o histórico remoto, os pré-requisitos de schema, os pontos de reescrita de RPCs, o estado do Storage, os duplicados de estorno e os privilégios directos da `service_role`. O script foi executado contra o projecto remoto sem efectuar alterações.

**Resultado do preflight remoto:**

- Todas as 13 versões B6 incluídas no plano ainda não constam em `supabase_migrations.schema_migrations`.
- O bucket privado `partner-payment-proofs`, as cinco colunas de metadados de comprovativos em `partner_ad_payment_orders`, a política de upload e a função `can_upload_partner_payment_proof(text)` ainda não existem.
- As seis âncoras de reescrita requeridas por B6.3–B6.6 e B6.11 foram encontradas nas definições actuais das RPCs remotas.
- A tabela `credit_purchase_decision_events` existe; a RPC `confirm_mpesa_credit_purchase` continua executável apenas por `service_role`.
- A prova de transferência bancária da compra de créditos usa um fluxo distinto do comprovativo de publicidade de parceiros: bucket privado `payment-proofs`, limite de 10 MB, upload por pasta do utilizador, validação de assinatura do ficheiro e política de INSERT que exige que o objecto exista e pertença ao requerente antes de aceitar `proof_path`. A política de eliminação só permite remover objectos ainda não referenciados por pedidos. O novo guard B6.1 exige `proof_path` para aprovação manual; a política remota existente já assegura a existência e titularidade do ficheiro no momento de criação do pedido.
- As funções/trigger B6.8–B6.9 e as RPCs B6.12 ainda não existem.
- Os sete conjuntos de tabelas financeiros verificados (`partner_ad_payment_orders`, `partner_ad_payment_adjustments`, `financial_payments`, `credit_purchase_requests`, `credit_payment_events`, `business_credit_wallets`, `credit_transactions`) estão vazios. Não existem grupos duplicados de estornos nos três tipos abrangidos por B6.8.
- A `service_role` ainda possui escrita directa na carteira e UPDATE/DELETE no ledger; as protecções B6.9–B6.10 não estão activas no remoto.

**Bloqueio do histórico de migrations:**

- O repositório contém 333 ficheiros de migration com timestamp e 7 ficheiros legados sem timestamp de 14 dígitos; o histórico remoto contém 273 registos.
- Existem 333 versões locais distintas; 109 coincidem com versões remotas, das quais 108 coincidem também no nome.
- Entre os nomes-base timestamped, 228 existem local e remotamente; 105 nomes locais não têm correspondência remota e 43 nomes remotos não têm ficheiro local correspondente. Existem 120 ficheiros locais cujo nome existe remotamente, mas com timestamp diferente.
- Existem 224 versões locais distintas sem registo remoto exacto. Isto não significa que todas estejam por aplicar: muitos nomes correspondem a migrations já registadas com timestamp diferente, e outras podem ter efeitos consolidados em migrations posteriores.
- Conflito resolvido no repositório: `b8_partner_opportunity_save_rpc` foi renomeada para `20261219180001_b8_partner_opportunity_save_rpc.sql`. O ficheiro `f378_business_shared_contacts_crm` mantém o timestamp local `20261219180000`, mas a versão já aplicada em produção é `20261219085846`. A função `partner_save_opportunity_f377` não existia no catálogo remoto no momento da verificação; a nova versão local está acima da última migration remota e não colide com outra versão local ou remota.
- A única correspondência exacta de versão com nome divergente é `20261124102553_f349_account_lifecycle_audit_and_profile_column_guard.sql`: o histórico remoto guarda o nome `20261124124000_f349_account_lifecycle_audit_and_profile_column_guard`. O catálogo confirma a tabela de auditoria, função de imutabilidade, trigger, RPC de alteração de estado e coluna `account_status`; também confirma que `authenticated` pode actualizar `full_name`, mas não `account_status`. O efeito funcional está aplicado; não se deve reaplicar nem reparar esse registo por causa da divergência textual.
- A migration B6.2 foi normalizada para `20261221105000`, depois da última migration remota (`20261219100203`) e depois da validação manual de compra de créditos (`20261221100000`). A migration B6.3 (`20261221120000`) continua a seguir-lhe, preservando a dependência.
- O snapshot detalhado das correspondências por ficheiro, versão e nome está em `docs/migration-history-reconciliation-20261221.csv` (383 registos entre ficheiros locais e entradas remotas). O CSV distingue versões exactas, nomes com timestamps divergentes, entradas locais sem correspondência, ficheiros legados e nomes remotos sem ficheiro local.

**B8-T05 — estado do ciclo de pedido de serviço:**

Foi criado `scripts/ops/b8-t05-production-preflight.sql`, exclusivamente read-only. A consulta ao catálogo remoto confirmou que a base contém a função de administração antiga e o trigger de histórico, mas não contém `respond_to_service_request(uuid,text)`, `admin_complete_service_request(uuid,text,text)`, a assinatura de administração com validade de proposta, a tabela `service_request_deliveries`, a coluna `quote_expires_at), os campos de auditoria da validade ou os índices correspondentes. O trigger remoto também não contém os ramos de notificação por reatribuição nem de alteração/validade de proposta.

As migrations locais `20261219100204`–`20261219150000` representam, portanto, uma evolução funcional real ainda não reflectida em produção. A sequência inclui aceitação/cancelamento pelo solicitante, notificações de atribuição, registo obrigatório de entrega, início de execução apenas pelo responsável atribuído, retries idempotentes e validade da proposta. A CI existente `service-request-history` não cobria estas seis migrations; foi acrescentado o job `service-request-t05-e2e` para aplicar a sequência completa em PostgreSQL isolado e testar esses invariantes. A execução do novo job ainda aguarda resultado.
**Actualização de validação B8-T05 (21/12/2026):** a execução CI `50814379159` confirmou sucesso no job geral de validação, no E2E financeiro B6.11–B6.12 e no job `partner-payment-proof-storage`, mas o novo `service-request-t05-e2e` falhou na verificação de repetição da decisão do solicitante. A análise do log identificou que a função final ordenava eventos por `created_at` e UUID para decidir qual era o último evento. Como `now()` em PostgreSQL é estável durante a transacção, eventos criados no mesmo fluxo podem partilhar timestamp; a ordenação pelo UUID não representa a sequência lógica. A migration final foi corrigida para reconhecer a repetição através da existência de um evento da mesma decisão, do mesmo solicitante e do mesmo pedido, sem depender dessa ordenação. Commit: `26b82c9a0d9162dae8a36d6bca17d146d39784bb`. A nova execução `50826652247` está na fila; o E2E só será considerado aprovado depois de o job concluir com sucesso. A correcção mantém a protecção do responsável atribuído introduzida no commit anterior.

A integração de aplicação em `lib/services/actions.ts` já chama `respond_to_service_request`, `admin_complete_service_request` e a assinatura de cinco parâmetros de `admin_update_service_request`. Como essas três rotas ainda não existem no catálogo de produção, as acções de resposta do solicitante, conclusão com comprovativo de entrega e gestão de prazo da proposta não estão disponíveis de forma funcional em produção até à aplicação controlada das migrations. A atribuição usa `admin_assign_service_request`, que existe no remoto.
A primeira execução de CI após a normalização do timestamp B6.2 detectou uma referência antiga ao nome do ficheiro em `tests/partner-payment-proof.test.ts`; a referência foi corrigida para `20261221105000_b6_partner_bank_transfer_proof_upload.sql` no commit `080dee096031c47fd49f3dd570ebb066cf4ad53d`. A pesquisa do repositório não encontrou outras referências ao nome antigo. A validação integral após esta correcção e o novo job B8-T05 ainda aguardam execução na fila do GitHub Actions.

**Decisão técnica de release:** não executar `supabase db push` nem aplicar a sequência B6 em lote neste estado. A aplicação convencional pode tentar processar versões históricas ausentes ou colidir com migrations locais ainda sem correspondência remota. Os dois conflitos concretos já identificados foram corrigidos no repositório: a versão duplicada de `b8_partner_opportunity_save_rpc` e a B6.2 fora de ordem. Falta concluir a reconciliação dos restantes 224 identificadores locais sem correspondência exacta, distinguindo migrations já aplicadas com timestamp diferente, migrations consolidadas em versões posteriores e alterações realmente pendentes. A sequência de release só será definida depois dessa comparação de efeitos, sem reparar o histórico remoto por suposição.

O script de preflight é apenas diagnóstico: não repara histórico, não aplica DDL, não altera dados, privilégios ou políticas. Nenhuma migration B6 foi aplicada em produção nesta intervenção.

**Fecho da validação E2E B8-T05 (21/12/2026):** o job `service-request-t05-e2e` concluiu com **success** na execução CI `50827080670`, commit `22129764bf94c97b8dcc87d7269fd509c7b71216`. O log confirma que o PostgreSQL 16 isolado foi iniciado, as onze migrations da sequência foram aplicadas sem erro e o script `scripts/ci/verify-service-request-t05-e2e.sql` terminou com `DO` e código de saída zero. Foram assim exercitados os cenários do fluxo: emissão/actualização de proposta, decisão do solicitante e repetição idempotente, atribuição/notificações, início de execução restrito ao responsável, bloqueio de conclusão genérica sem entrega, conclusão com registo de entrega e repetição segura, e rejeição de proposta expirada. O job específico B8-T05 está aprovado; não depende da aprovação integral de todos os jobs do workflow. A execução global ainda tem um job alheio ao B8-T05 com falha de infraestrutura no pull da imagem PostgreSQL (limite de dados do registry) e o job `validate` ainda estava em execução na última consulta. Esta aprovação E2E é de ambiente isolado; não significa que as migrations tenham sido aplicadas em produção. O preflight remoto continua a confirmar que os efeitos B8-T05 estão ausentes em produção.


**Preparação controlada de release B8-T05 (21/12/2026):** a reconciliação do histórico remoto confirmou que a última migration registada em produção é `20261219100203_b9_marketplace_progress_state_machine`. A primeira migration B8-T05 estava originalmente versionada como `20261219100000`, dois minutos e três segundos antes da cabeça remota, embora tenha sido criada como evolução posterior. Para impedir que uma migration pendente seja executada logicamente antes de uma migration já aplicada, a primeira tranche foi renumerada para `20261219100204_b8_t05_requester_quote_decision`, imediatamente depois da cabeça remota e antes das restantes cinco migrations. A sequência passa a ser `20261219100204`, `20261219110000`, `20261219120000`, `20261219130000`, `20261219140000`, `20261219150000`. A CI E2E foi actualizada para aplicar o novo caminho; o ficheiro antigo foi removido. Commits de preparação: `e24fe96fab7816c3e9be265b174ed4bdc6d89818`, `509f0ce622f7f07de37d9dcecf2d0bd1123e117f` e `4cfe7f57b4ba7b1732f233c39432982eac876667` (mais remoção do caminho antigo).

A leitura do catálogo de produção confirma que a sequência de seis migrations continua ausente do histórico remoto. Também confirma que as dependências-base `service_requests.assigned_to`, `requester_user_id`, `requester_business_id`, `businesses.owner_id`, `business_members.role`, os campos-base de histórico e os campos de atribuição no log administrativo existem. A trigger de estado ainda está limitada a `INSERT OR UPDATE OF status`; não existe a tabela de entregas, nem os campos/índices de validade de proposta. As funções `respond_to_service_request` e `admin_complete_service_request` e a assinatura de cinco parâmetros de `admin_update_service_request` não existem. Estes resultados confirmam que o preflight deve tratar a tranche como inteiramente pendente, sem reaplicar as migrations base F372/F365/B8 já registadas remotamente.

Foi expandido `scripts/ops/b8-t05-production-preflight.sql` para verificar: sequência e histórico remoto; existência das funções/RPCs e objectos; dependências de esquema; trigger e ramos de notificação; e, após aplicação, RLS, políticas e privilégios da tabela de entregas. O script contém apenas consultas `SELECT`. A preparação de release ainda requer uma execução final do preflight imediatamente antes da janela de mudança, backup/restore point, validação de que não existem alterações concorrentes ao esquema e aplicação sequencial das seis migrations pendentes. A aplicação em produção não foi autorizada nem executada nesta intervenção. Não foi usado `supabase db push`, não foram alterados dados, permissões, políticas ou funções de produção e não houve deploy.
