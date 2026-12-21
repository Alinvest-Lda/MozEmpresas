# Reauditoria de segurança e privilégios — 21/12/2026

**Projecto Supabase:** `zikjvjzbbfzrelbkaaci`  
**Método:** consultas read-only ao catálogo PostgreSQL e leitura actualizada dos Security/Performance Advisors.  
**Alterações de produção:** nenhuma.

## 1. Resultado confirmado

| Verificação | Resultado |
|---|---:|
| Tabelas com RLS activo e sem políticas | 20 |
| Dessas tabelas com DML/SELECT directo concedido a anon/authenticated | 0 |
| Funções SECURITY DEFINER em public executáveis por authenticated sinalizadas pelo Advisor | 80 |
| Funções SECURITY DEFINER sem search_path explícito | Não recontado nesta consulta; manter verificação separada |
| Protecção Auth contra passwords comprometidas | Desactivada |
| Avisos de foreign keys sem índice | 16 |
| Grupos com múltiplas políticas permissivas | 30 |
| Políticas com auth/current_setting reavaliado por linha | 12 |
| Índices sinalizados como não utilizados | 140 |

A consulta directa confirmou, para cada uma das 20 tabelas sem políticas, ausência de privilégios directos SELECT/INSERT/UPDATE/DELETE para `anon` e `authenticated`. O aviso RLS não prova, neste conjunto, exposição directa pela Data API. Não criar políticas genéricas só para eliminar o aviso.

A função `private.partner_access_grants` foi revalidada nesta consulta: RLS continua desactivado, não existem políticas e não há privilégios directos SELECT/INSERT/UPDATE/DELETE para `anon` ou `authenticated`. A migration local `20261217190000_b8_private_partner_access_grants_rls.sql` não consta do histórico e está fora de ordem face à cabeça remota `20261219100203`. Não aplicar nem reparar o histórico por suposição; preparar uma migration forward-only com timestamp posterior, depois de confirmar que nenhum efeito posterior já a consolidou.

## 2. Funções SECURITY DEFINER — tratamento por risco

O Advisor sinaliza 80 funções executáveis por `authenticated`. A consulta de catálogo confirmou que nenhuma das 80 é executável por `anon`; 74 referenciam `auth.uid()` e as seis restantes são RPCs de leitura Parceiro que delegam o escopo a `current_partner_account_id()`/helpers de contexto. A triagem estática não encontrou funções `admin_*` sem referências a identidade ou helpers administrativos comuns. Isto é uma triagem de padrões, não uma prova de autorização correcta nem 80 vulnerabilidades comprovadas.

A consulta de catálogo agrupou as funções não `admin_*` e confirmou:
- As funções de contexto e operações de negócio usam identidade `auth.uid()` ou delegam a resolução de conta a helpers específicos.
- As seis RPCs de leitura do portal Parceiro não contêm necessariamente `auth.uid()` no corpo; dependem de `current_partner_account_id()` e do contexto activo. Devem ser testadas com duas contas distintas, utilizador sem associação e membership suspensa.
- As funções de convite e criação de conta devem ser verificadas com token expirado, replay, e-mail divergente e tentativa concorrente.
- As funções administrativas devem ser testadas por chamada RPC directa com utilizador normal, operador sem privilégio suficiente e Super Admin.

Não revogar EXECUTE em bloco. A alteração de grants pode quebrar fluxos legítimos e não substitui a validação semântica do corpo da função.

O relatório agregado actual também sinaliza 30 grupos de políticas permissivas. O PostgreSQL combina políticas permissivas aplicáveis com OR; a revisão deve considerar a expressão efectiva de cada tabela/comando e não eliminar políticas apenas para reduzir a contagem. Foram listados grupos em empresas, listagens, anexos/media, comércio, documentos/pagamentos, oportunidades, promoções e relações de parceiros.

## 3. Matriz de testes negativos ainda necessária

1. **Parceiros:** duas organizações A/B; utilizador A não lê nem altera dados, métricas, campanhas, oportunidades, documentos ou membros de B.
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
- `private.partner_access_grants`: **pendente de defesa adicional**; RLS desligado mas sem privilégios directos de cliente. O timestamp da migration existente é anterior à cabeça remota, exigindo reconciliação antes de qualquer alteração.
- SECURITY DEFINER: **revisão semântica em curso**, sem revogação em massa.
- Isolamento de Parceiros: **teste E2E entre duas organizações ainda pendente**.
- Auth leaked-password protection: **pendente de configuração/plano**.
- Foreign keys: **16 avisos pendentes de reconciliação e avaliação de carga**.
- Composição RLS/performance: **30 grupos de políticas permissivas, 12 políticas com initplan e 140 índices sem utilização observada**; revisão selectiva pendente.
- Produção: nenhuma alteração realizada.

Este relatório não declara o sistema seguro de forma global; delimita o que foi confirmado e o que ainda exige prova comportamental.
