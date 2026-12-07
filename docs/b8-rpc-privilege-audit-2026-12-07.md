# B8-T09 — auditoria de RPCs privilegiadas e grants efectivos

Data: 07/12/2026  
Ambiente consultado: projecto Supabase MozEmpresas ligado  
Método: consultas SQL read-only a `pg_proc`, `pg_namespace`, ACLs efectivas, privilégios por role, `pg_get_functiondef`, configuração `proconfig`, migration ledger e Security Advisor. Nenhuma função foi executada para alterar dados; nenhuma DDL ou alteração de grants foi aplicada ao ambiente ligado.

## 1. Resumo quantitativo do ambiente ligado

| Indicador | Resultado |
|---|---:|
| Funções `SECURITY DEFINER` no schema público | 106 |
| Funções sem `search_path` explícito | 0 |
| Funções `SECURITY DEFINER` executáveis por `anon` | 4 |
| Funções `SECURITY DEFINER` executáveis por `authenticated` | 64 |
| Funções administrativas `admin_%` com `SECURITY DEFINER` | 38 |
| Funções administrativas executáveis por `authenticated` | 37 |
| Funções administrativas executáveis por `anon` | 0 |

Todos os 38 RPCs administrativos observados têm `search_path` explícito. A leitura das definições devolveu marcador de validação administrativa em cada uma das 38 funções: consulta a `platform_members` com `active=true` e papel `super_admin`, ou chamada a `is_super_admin()`. Os 37 RPCs administrativos concedidos a `authenticated` continuam a exigir esta validação dentro da própria função; a permissão EXECUTE não equivale, por si só, a autorização de negócio.

Uma sobrecarga antiga de `admin_issue_partner_ad_payment(p_campaign_id uuid,p_payment_method text)` não está concedida a `authenticated` nem a `anon`. A versão actual com preço explícito é executável por `authenticated` e contém a verificação Super Admin.

## 2. Interpretação do Security Advisor

O Security Advisor reporta:
- 64 funções `SECURITY DEFINER` executáveis por `authenticated`;
- 4 funções `SECURITY DEFINER` executáveis por `anon`;
- protecção de passwords comprometidas desactivada no Supabase Auth.

A contagem do linter é um indicador de superfície de exposição, não prova automática de bypass. Os RPCs administrativos precisam de continuar chamáveis a partir das server actions autenticadas; por isso, não se deve revogar em bloco EXECUTE a `authenticated` sem migrar cada fluxo para um wrapper de serviço. A autorização efectiva deve continuar dentro do RPC, com actor obtido de `auth.uid()`, estado activo e papel `super_admin`.

Não foi identificada função pública `SECURITY DEFINER` sem configuração explícita de `search_path`. As configurações observadas terminam em `pg_temp`, conforme a migração histórica `20261027100000_harden_security_definer_search_path.sql`.

## 3. Duas exposições confirmadas no ambiente ligado

### 3.1 RPCs de decisão e interesse publicitário

O ambiente ligado ainda permite EXECUTE por `anon` e `authenticated` em:
- `public.get_ad_decision(text,uuid,text,text,jsonb)`
- `public.record_ad_interest(text,uuid,text[],jsonb)`

Isto permite chamar directamente o PostgREST RPC e contornar os limites de taxa, validação do corpo e observabilidade das rotas `POST /api/ads/decision`. O código actual da branch já usa `createAdminClient()` e wrappers internos de serviço, e a migração `20261207140000_b8_t09_private_ad_decision_rpcs.sql`:
- revoga EXECUTE dos dois RPCs internos a `PUBLIC`, `anon`, `authenticated` e `service_role`;
- cria `get_ad_decision_server` e `record_ad_interest_server`;
- concede os wrappers apenas a `service_role`;
- propaga a identidade verificada pelo servidor para as rotinas internas;
- retira EXECUTE directo dos papéis API às funções trigger-only identificadas.

O fixture `scripts/ci/verify-b8-ad-rpc-boundary.sql` testa a ausência de EXECUTE directo, a exclusividade dos wrappers e a propagação da identidade. A migração não consta do migration ledger do ambiente ligado.

### 3.2 Validação pública de convites de parceiro

O ambiente ligado ainda permite EXECUTE por `anon` e `authenticated` em `public.partner_access_validate(text)`. A função recebe o hash SHA-256 do token de convite e devolve email e expiração quando o convite está pendente e válido. O token é bearer material: quem conhece o hash pode consultar o email associado.

A branch já chama a validação através de `createAdminClient()` numa server action que aplica limite de 10 tentativas por 60 segundos, valida o token original e calcula o hash no servidor. A migração `20261207150000_b8_t09_partner_access_server_validation.sql` revoga EXECUTE de `PUBLIC`, `anon` e `authenticated`, mantendo apenas `service_role`. Também qualifica `g.expires_at` no UPDATE para eliminar ambiguidade com o parâmetro OUT `expires_at`.

O fixture `scripts/ci/verify-b8-partner-access-validation.sql` verifica que os papéis de cliente não conseguem executar a função, que service_role mantém acesso e que tokens válidos/desconhecidos/expirados produzem o resultado esperado. A migração não consta do migration ledger do ambiente ligado.

## 4. RPCs públicas intencionais que permanecem

- `public.home_ad_slots()` é uma leitura pública do catálogo de campanhas activas na superfície HOME. Não executa mutações e a consulta limita o resultado a duas campanhas activas dentro da janela temporal. A permissão pública é intencional no desenho actual.
- `public.partner_access_validate(text)` deixa de ser pública após a migração B8 descrita acima.
- `get_ad_decision` e `record_ad_interest` deixam de ser endpoints RPC públicos após a migração B8; o tráfego passa pela rota limitada por IP e wrappers service-role.

## 5. Estado do migration ledger ligado

A listagem de migrações do projecto ligado termina em versões de 28/11/2026. Nenhuma das migrações B8 de 07/12/2026 aparece no ledger, incluindo:
- `20261207140000_b8_t09_private_ad_decision_rpcs.sql`
- `20261207150000_b8_t09_partner_access_server_validation.sql`
- migrações subsequentes de fronteiras de acesso, Storage e anexos.

Assim, as correcções estão presentes na branch e nos testes isolados, mas ainda não estão activas no projecto Supabase ligado. Não foi executado qualquer rollout.

## 6. CI e evidência isolada

Commit observado: `e356008a37af42cfea9bec8ba695cfac70c80d6c`  
GitHub Actions run: [47877200210](https://github.com/Alinvest-Lda/MozEmpresas/actions/runs/47877200210)

Os cinco jobs terminaram com sucesso:
- `validate`
- `migration-hardening`
- `advertising-lifecycle`
- `advertising-bank-transfer-lifecycle`
- `advertising-event-atomicity`

O job `migration-hardening` inclui fixtures PostgreSQL isoladas para os dois novos limites RPC: publicidade e validação de convites de parceiro. CI verde confirma os testes isolados e o build no commit indicado; não confirma a aplicação das migrações ao projecto ligado nem validação de produção.

## 7. Critérios ainda pendentes para M1

1. Aplicar as migrações B8 apenas num ambiente Supabase não produtivo e validar a reconciliação do ledger antes de qualquer operação.
2. Confirmar que `anon` e `authenticated` deixam de executar directamente `get_ad_decision`, `record_ad_interest` e `partner_access_validate`.
3. Confirmar que `service_role` executa os wrappers e a validação de convite, enquanto os endpoints públicos continuam funcionais através das rotas limitadas por IP.
4. Testar a activação de convite, incluindo token inválido, expirado, reutilizado, identidade/email divergente e conta já activa.
5. Rever individualmente as 64 funções SECURITY DEFINER executáveis por authenticated que não são `admin_%`, confirmando isolamento por proprietário/conta e ausência de IDOR. A classificação heurística por `auth.uid()` não substitui revisão completa de cada corpo.
6. Decidir com o responsável de segurança se a protecção de passwords comprometidas deve ser activada no Supabase Auth, após avaliar a política de passwords e o impacto sobre os utilizadores.
7. Executar nova leitura do Security Advisor após a validação não produtiva e registar a diferença dos findings.

## 8. Decisão operacional

- A auditoria de metadados e permissões dos RPCs privilegiados está concluída em modo read-only.
- Não foi encontrado `search_path` em falta nas 106 funções públicas `SECURITY DEFINER`.
- As 38 funções administrativas observadas têm marcador de verificação Super Admin dentro da função; 37 são executáveis por authenticated, conforme o fluxo actual.
- Foram confirmados dois caminhos de bypass de rate limit no ambiente ligado: RPCs de decisão/interesse publicitário e validação de convites de parceiro. As correcções existem na branch e passam fixtures isolados, mas ainda não foram aplicadas ao ambiente ligado.
- Não foi executado DDL, alteração de grants, leitura de segredos, migração, merge ou deployment.
- M1/B8 permanece aberto até à validação não produtiva e aprovação explícita do rollout.
