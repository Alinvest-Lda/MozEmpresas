# Reconciliação do histórico de migrações Supabase — 07/12/2026

## Objectivo e limites

Auditoria exclusivamente read-only ao histórico de migrações do projecto Supabase principal, comparando o migration ledger remoto com os ficheiros das branches `main` e `closure/m1-b8`.

Não foram executados DDL, `db push`, `migration repair`, alterações de grants/RLS, nem escrita de dados. Esta análise não autoriza a aplicação das migrações.

## Resumo quantitativo

| Origem | Migrações timestamped | Versões ausentes no ledger remoto | Versões com nome lógico já presente no ledger |
|---|---:|---:|---:|
| Supabase principal (ledger) | 219 | — | — |
| Repositório `main` | 247 | 175 | 105 |
| Branch `closure/m1-b8` | 275 | 203 | 105 |

A branch de fecho contém 28 ficheiros timestamped adicionais em relação à `main`, correspondentes às intervenções B8 documentadas nesta branch.

Os números de “versões ausentes” comparam exclusivamente o identificador timestamp de cada ficheiro com a coluna `version` do ledger. A coincidência de nome lógico não prova que o conteúdo SQL seja idêntico ao que foi aplicado anteriormente.

## Achados que impedem um push convencional

### 1. Divergência de histórico

Na branch `closure/m1-b8`, 203 identificadores de migração não constam no ledger remoto. Em 105 desses casos, o nome lógico da migração já existe no ledger, mas associado a outro identificador timestamp.

Isto é compatível com renumeração/reorganização histórica do repositório. Porém, o Supabase identifica migrações pelo identificador de versão, não por uma equivalência semântica inferida pelo nome. Um `db push` sem reconciliação pode tentar executar novamente SQL cujo efeito já existe, provocar conflitos de objectos ou reaplicar alterações não idempotentes.

Existem ainda 98 ficheiros da branch cujo nome lógico não aparece no ledger remoto. Estes exigem classificação individual como migrações realmente pendentes, migrações substituídas ou alterações já aplicadas sob outro nome.

### 2. Colisão de identificador timestamp

O repositório `main` e a branch `closure/m1-b8` contêm dois ficheiros com o mesmo identificador:

- `20261124180000_f361_partner_operational_reconciliation.sql`
- `20261124180000_f372_service_request_atomic_history_notifications.sql`

O identificador de versão deve ser único. A colisão tem de ser resolvida antes de se usar a pasta como sequência de migrações. O ledger remoto contém os nomes lógicos correspondentes com versões diferentes, pelo que a correcção não deve consistir em renumerar ficheiros sem verificar o histórico e o estado real dos objectos.

### 3. Migrações históricas ausentes no ledger, apesar de serem pré-requisitos

A migração `20261125130000_f365_service_request_reasoned_admin_actions.sql` cria `public.service_request_admin_events`, usada pela migração B8-T05 `20261204180000_b8_t05_service_request_assignment.sql`.

A tabela não existe actualmente no projecto principal e a versão `20261125130000` não consta do ledger remoto. O ficheiro criador existe no repositório e tem timestamp anterior às migrações B8. Assim, a ausência da tabela não demonstra, isoladamente, um erro em B8-T05; demonstra que o pré-requisito ainda não foi aplicado no ambiente principal e deve ser incluído na sequência reconciliada.

### 4. Configuração M-Pesa

A tabela `private.mpesa_gateway_config` e a tabela de auditoria `private.mpesa_gateway_config_audit` ainda não existem no projecto principal. A sua criação está prevista na migração `20261129210000_mpesa_vault_manual_configuration.sql`, que também não consta do ledger remoto.

Esta migração é pré-requisito para as migrações posteriores de auditoria, configuração justificada e leitura da configuração runtime. Não devem ser aplicadas isoladamente sem validar a extensão Vault, os grants, a execução service-role e a compatibilidade da Edge Function.

## Sequência segura recomendada

1. Congelar a aplicação de migrações no projecto principal até concluir a reconciliação.
2. Resolver a colisão `20261124180000` com base no conteúdo e no ledger, sem alterar o histórico remoto.
3. Construir uma matriz para cada ficheiro da branch: versão local, versão remota correspondente (se existir), nome lógico, hash/conteúdo, objectos criados/alterados, pré-requisitos, estado real no esquema e decisão (já aplicado, pendente, substituído ou obsoleto).
4. Verificar os 105 casos de nomes lógicos coincidentes; não marcar versões como aplicadas apenas por coincidência de nome.
5. Verificar os 98 casos sem nome lógico coincidente, incluindo dependências e efeitos já presentes no esquema.
6. Preparar uma sequência reconciliada e validá-la num ambiente Supabase não produtivo com o mesmo baseline de esquema.
7. Executar testes funcionais de Storage, permissões, RPCs, fluxos financeiros, publicidade, serviços e notificações nesse ambiente.
8. Só depois apresentar plano de aplicação ao projecto principal para aprovação específica.

## Estado de execução

- [x] Leitura do migration ledger remoto.
- [x] Listagem dos ficheiros de migração em `main` e `closure/m1-b8`.
- [x] Comparação por identificador timestamp e nome lógico.
- [x] Identificação da colisão de versão.
- [x] Verificação read-only da existência das tabelas M-Pesa e de eventos administrativos de pedidos de serviços.
- [ ] Reconciliação individual dos 203 identificadores ausentes.
- [ ] Validação dinâmica em ambiente não produtivo.
- [ ] Aplicação no projecto principal mediante aprovação.

**Conclusão:** M1/B8 não está pronto para aplicação no Supabase principal. O bloqueio imediato não é apenas uma migração B8 específica; é a divergência do histórico de migrações e a colisão de versão no próprio repositório. Nenhuma alteração foi aplicada ao Supabase.
