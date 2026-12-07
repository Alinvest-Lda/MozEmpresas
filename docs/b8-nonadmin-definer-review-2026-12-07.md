# B8-T09 — revisão complementar de SECURITY DEFINER não administrativas

Data: 07/12/2026  
Ambiente: Supabase ligado, apenas leitura.  
Objectivo: completar a revisão inicial das funções SECURITY DEFINER executáveis por authenticated que não pertencem ao grupo `admin_%`.

## 1. Universo analisado

A consulta ao catálogo PostgreSQL identificou 27 funções públicas `SECURITY DEFINER` não administrativas com EXECUTE para `authenticated`. A revisão cruzou:
- assinatura e volatilidade;
- EXECUTE efectivo de `anon` e `authenticated`;
- configuração `search_path`;
- referência directa a `auth.uid()`;
- chamadas a helpers de identidade/tenant;
- condições de propriedade, papel ou associação empresarial;
- operações de escrita, pagamentos, convites e suporte.

Todas as 27 têm `search_path` explícito. Nenhuma das 27 concede EXECUTE a `anon`, excepto as duas RPCs publicitárias já identificadas e tratadas no plano de correcção; estas são as funções `get_ad_decision` e `record_ad_interest`. A leitura pública de catálogo `home_ad_slots()` é a terceira função pública SECURITY DEFINER relevante no universo global e é intencional.

## 2. Funções de parceiro que delegam a identidade

Seis funções não contêm `auth.uid()` directamente no corpo, mas delegam a filtragem a `current_partner_account_id()`:
- `partner_account_members_list()`
- `partner_account_profile()`
- `partner_ad_campaign_metrics()`
- `partner_ad_campaigns_list()`
- `partner_ad_products_list()`
- `partner_entitlements_list()`

A função auxiliar devolve um account_id apenas quando o utilizador autenticado tem uma associação activa, o perfil está activo, a conta está ACTIVE e o portal está habilitado; exige exactamente uma conta elegível. Sem conta elegível, a função devolve NULL. As cinco funções de dados filtram os registos pelo account_id devolvido. `partner_ad_products_list()` expõe o catálogo de produtos activos a qualquer utilizador autenticado, mas o indicador de disponibilidade de pagamento por créditos só é verdadeiro quando existe conta de parceiro válida ligada a carteira com saldo suficiente. A exposição do catálogo é considerada informação comercial pública, não dado de tenant.

## 3. Operações de escrita revistas

- `create_mpesa_platform_service_order` e `purchase_platform_service_with_credits`: comparam `p_user_id` com `auth.uid()`, verificam proprietário ou membro com papel permitido, usam chave de idempotência e bloqueios transaccionais para impedir duplicação/concorrência.
- `purchase_promotion_with_credits` e `request_promotion_with_mpesa`: exigem sessão, validam gestão da empresa, produto activo e associação do anúncio à empresa, com bloqueio de linha do produto para controlar capacidade.
- `partner_ad_request`: valida associação de parceiro e papel `owner/manager`, produto, datas, alvos e método de pagamento.
- `partner_access_create`: exige membro Super Admin activo dentro do RPC e valida email, hash, expiração e conta.
- `partner_access_claim`: exige que `p_user_id=auth.uid()`, confirma email da conta Auth, estado do perfil, validade do convite e exclusividade da associação à conta.
- `reply_to_support_ticket`: limita a resposta ao ticket do próprio utilizador.
- `reply_to_support_ticket_as_staff`: exige Super Admin activo e bloqueia tickets fechados/resolvidos.
- `request_own_account_status`: permite apenas alteração do próprio estado, protege o último Super Admin activo e regista a acção em `account_admin_audit_log`.
- `update_own_opportunity_application_submission`: limita a alteração à candidatura do próprio utilizador, enquanto submetida e dentro da janela da oportunidade, e valida gestão da empresa indicada.

## 4. Funções de leitura e identidade

- `business_ad_campaign_metrics()` filtra métricas pelo proprietário ou membros autorizados da empresa.
- `current_partner_account_id()`, `current_partner_opportunity_role()`, `partner_account_context()`, `is_partner_account()` e `is_super_admin()` são helpers de identidade/role e dependem do actor autenticado e do estado activo das relações.
- `home_ad_slots()` não exige identidade e é uma leitura pública, limitada a duas campanhas activas/publicadas na superfície HOME e dentro da janela temporal.
- `get_ad_decision` e `record_ad_interest` são escritas/decisões de telemetria publicitária com EXECUTE público no ambiente ligado; não são leitura pública de catálogo e estão abrangidas pelas migrações B8 de wrapper service-role.

## 5. Resultado e limitações

Na revisão estática dos 27 corpos não foi identificado outro caso de acesso cruzado entre tenants além dos dois RPCs publicitários e da validação pública de convites já documentados. As funções de parceiro que não consultam directamente `auth.uid()` utilizam o helper de conta, cujo comportamento foi também inspeccionado.

A análise é de definição e ACL, não teste dinâmico com tokens de utilizadores de tenants distintos. Para fechar a prova de isolamento ainda são necessários testes de integração com:
1. parceiro activo da conta A a tentar ler/alterar IDs da conta B;
2. parceiro suspenso/inactivo e utilizador sem conta atribuída;
3. membro com papel insuficiente;
4. utilizador comum a chamar RPCs de staff/admin;
5. retries concorrentes de compras e campanhas;
6. convite expirado, reutilizado, email divergente e conta já atribuída.

## 6. Conclusão operacional

- A revisão estática complementar das 27 funções não administrativas foi concluída.
- Nenhuma nova migração de correcção foi considerada necessária com base nesta revisão estática.
- Mantêm-se os três pontos já identificados: RPCs de publicidade ainda públicas no projecto ligado, validação de convite ainda pública no projecto ligado, e leitura pública intencional de `home_ad_slots()`.
- A branch contém migrações para os dois primeiros pontos; o projecto ligado ainda não as recebeu.
- Sem DDL, alterações de grants, migrações, merge ou deployment.
- A validação dinâmica não produtiva continua pendente e M1/B8 permanece aberto.
