# Reauditoria pós-migrations — 25/12/2026

**Repositório:** `Alinvest-Lda/MozEmpresas`  
**Branch:** `main`  
**Supabase:** `zikjvjzbbfzrelbkaaci`  
**Commit auditado:** `a6de244152f6b551c0aaabe7939cd2d0d4d78b8f`  
**CI:** execução `51746703711`, conclusão `success` (28 jobs, sem falhas).

## 1. Fecho estrutural da tranche

As migrations F3.56/F3.57 e a cadeia de governação administrativa, RBAC, retirada do portal externo Parceiro, backoffice, benefícios e escritor de eventos publicitários constam do ledger remoto, com versões de execução de 25/12/2026. A migration inicial RBAC foi aplicada antes das dependências F3.56/F3.57; estas foram aplicadas posteriormente. O ledger remoto regista todas as etapas executadas, mas os timestamps de execução diferem dos nomes originais dos ficheiros. Não editar retroactivamente o ledger.

Estado pós-flight confirmado:
- `platform_role_permissions` existe, com 53 entradas.
- `platform_staff_audit_log` existe.
- `has_platform_permission(text)`, RPCs de gestão de staff, RPC de benefícios e escritor de eventos publicitários existem.
- Membros externos Parceiro activos: 0.
- Convites externos pendentes: 0.
- Modelos operacionais legados: 0.
- Permissões comerciais legadas em funções antigas: 0.
- Tabelas públicas sem RLS: 0.

## 2. CI e E2E

A execução CI `51746703711` terminou com sucesso. Todos os 28 jobs terminaram sem falhas, incluindo:
- `platform-staff-governance-e2e`;
- `partner-document-access-audit`;
- `partner-refund-guards`;
- `advertising-event-atomicity`;
- `migration-hardening`;
- `credit-ledger-integrity`;
- `credit-purchase-settlement-e2e`;
- validação de 37 migrations, testes unitários, TypeScript, lint, auditoria de dependências e build de produção.

O CI é evidência de execução isolada. Não prova por si só que todos os fluxos de produção foram exercitados com identidades reais nem que a publicação está autorizada.

## 3. Segurança — catálogo e RLS

Consulta directa ao catálogo:
- Funções `SECURITY DEFINER` em `public`: 140.
- Executáveis por `anon`: 0.
- Executáveis por `authenticated`: 82.
- Sem `search_path` explícito: 0.
- Tabelas públicas sem RLS: 0.

Os 82 avisos do Advisor para funções `SECURITY DEFINER` executáveis por `authenticated` são superfície RPC autenticada, não 82 vulnerabilidades comprovadas. A revisão anterior documenta a regra de não revogar EXECUTE em massa. Deve continuar a validação semântica de cada RPC e dos seus consumidores, sobretudo para funções administrativas e mutações de Parceiros.

O Security Advisor reporta 22 tabelas com RLS activo sem políticas. A consulta directa identificou as tabelas públicas correspondentes sem qualquer privilégio directo de SELECT/INSERT/UPDATE/DELETE para `anon` ou `authenticated`. Isto é deny-by-default e não deve ser “corrigido” com políticas genéricas. O aviso inclui também tabelas no schema `private`.

O único grant de escrita directo de `anon` encontrado em tabelas públicas é INSERT em `platform_conversion_events`, coberto pela política `visitors record conversion events`, que apenas aceita `user_id IS NULL` ou a identidade autenticada corrente. O acesso deve permanecer sujeito a monitorização anti-abuso e rate limiting.

## 4. Security Advisor — pendências classificadas

- 82 funções públicas `SECURITY DEFINER` executáveis por authenticated: revisão de autorização por função em curso; sem revogação global.
- 22 tabelas RLS sem políticas: classificadas como deny-by-default, sem grants directos de cliente nas tabelas públicas inspeccionadas.
- `auth_leaked_password_protection`: permanece desactivado no plano Supabase actual; a mitigação aplicacional Pwned Passwords documentada anteriormente não substitui a protecção nativa para todos os caminhos Auth.
- Health Advisor: sem findings.

## 5. Performance Advisor

Findings actuais:
- 19 foreign keys sem índice de cobertura;
- 143 índices não utilizados;
- 40 grupos de políticas permissivas múltiplas.

Não foram feitas alterações em massa. As políticas permissivas combinam-se por OR; remover uma política sem analisar o conjunto pode alterar ou bloquear fluxos legítimos. Os índices sem utilização precisam de janela de observação e verificação de constraints/workloads antes de qualquer remoção. As foreign keys exigem comparação com índices existentes e análise de carga.

## 6. Pendências E2E que continuam abertas

1. Testes negativos de mutações Parceiro entre duas organizações, incluindo oportunidades, documentos e membros, depois da retirada do portal externo; provar que só staff autorizado consegue executar as operações de backoffice.
2. Testes directos das RPCs administrativas com utilizador comum, staff sem permissão e Super Admin, cobrindo autorização por permissão granular e ausência de efeitos laterais em chamadas negadas.
3. Testes de convites antigos/revogados, replay, expiração, identidade divergente e concorrência, apenas para os fluxos de convite ainda válidos no modelo actual.
4. Isolamento financeiro e imutabilidade append-only para os fluxos de backoffice remanescentes.
5. Rever os 40 grupos de políticas permissivas e os 19 índices de foreign keys de forma selectiva.
6. Rever o único INSERT anónimo de conversões com testes de abuso/rate-limit.

## 7. Decisão de release

**Fechado nesta tranche:** cadeia estrutural aplicada, RBAC criado, portal externo Parceiro retirado, CI integral verde, RLS sem exposição directa identificada nas tabelas sem políticas.

**Ainda não fechado:** prova comportamental negativa completa de mutações administrativas/Parceiro e financeiro; configuração Auth de password comprometida; triagem de performance; smoke tests de produção que dependam de sessão/secrets.

**Produção:** não foi feito deploy no Vercel. Esta auditoria não autoriza publicação. O bypass da branch `main` não foi alterado.

Não atribuir uma percentagem global de fecho do produto a partir desta tranche. O marcador histórico de 89% não foi recalculado nesta auditoria.
