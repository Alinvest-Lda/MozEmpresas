# B8-T05 — sequência de libertação e recuperação

## Âmbito
Seis migrations da tranche B8-T05, por ordem estrita:
1. 20261219100204_b8_t05_requester_quote_decision.sql
2. 20261219110000_b8_t05_assignment_notifications.sql
3. 20261219120000_b8_t05_service_request_delivery.sql
4. 20261219130000_b8_t05_assignee_execution_start.sql
5. 20261219140000_b8_t05_service_request_safe_retries.sql
6. 20261219150000_b8_t05_service_quote_validity.sql

## Antes da aplicação
- Obter autorização explícita do proprietário para a janela de alteração.
- Confirmar backup/PITR disponível e identificar responsável operacional.
- Executar scripts/ops/b8-t05-production-preflight.sql integralmente, statement a statement.
- Confirmar que as seis versões ainda não estão registadas, que as dependências-base existem e que a cabeça remota é compatível com 20261219100203. Se qualquer migration já estiver registada, parar e reconciliar o estado real; não forçar nem editar histórico.
- Confirmar que não há outra execução de migrations concorrente.
- Aplicar apenas as seis migrations listadas, pela ordem, usando o mecanismo normal de migrations. Não executar SQL manualmente em produção nem usar db push.

## Depois da aplicação
- Executar scripts/ops/b8-t05-production-postflight.sql integralmente, statement a statement.
- Confirmar as seis versões registadas, RPCs finais, remoção da assinatura antiga, tabela de entregas, índices, RLS e privilégios.
- Executar testes funcionais autenticados em ambiente controlado: decisão do solicitante, atribuição e notificações, início apenas pelo responsável, conclusão com registo de entrega, repetição idempotente e expiração da proposta.
- Verificar logs de erros e falhas de notificações; não usar dados reais de clientes como dados de teste.
- Guardar resultados e timestamp no registo de libertação.

## Recuperação
- Não há rollback automático recomendado: a tranche altera funções e trigger em uso e cria estrutura com dados potencialmente válidos.
- Se uma migration falhar, parar imediatamente; não avançar para a seguinte. Recolher erro completo, versão registada, catálogo e estado transaccional.
- Se a migration falhada tiver sido revertida pela transacção, corrigir a causa e reexecutar apenas após revisão.
- Se alguma migration tiver sido aplicada e a tranche ficar parcialmente concluída, manter a base no estado aplicado e preparar uma migration correctiva *forward-only*, revista e testada em CI. Não apagar registos de histórico nem remover dados/tabelas para simular rollback.
- Em incidente com impacto de dados, suspender operações afectadas e activar recuperação PITR/backup segundo o procedimento do fornecedor, com decisão do proprietário. Validar integridade antes de reabrir.
- Qualquer hotfix, migration correctiva ou restauração em produção exige autorização explícita.

## Limites
Este pacote é preparação operacional. Não aplica migrations, não altera dados de produção e não autoriza deploy/publicação.
