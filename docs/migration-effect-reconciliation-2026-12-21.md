# Reconciliação de migrations por efeitos — actualização de 21/12/2026

**Projecto:** zikjvjzbbfzrelbkaaci  
**Cabeça remota observada:** 20261219100203_b9_marketplace_progress_state_machine  
**Método:** inventário local/remote por versão e nome, seguido de verificação read-only do catálogo para os blocos prioritários.  
**Sem alterações:** não houve replay, migration repair, edição do histórico, DDL ou alteração de dados.

## 1. Inventário local/remote

O snapshot `docs/migration-history-reconciliation-20261221.csv` foi regenerado a partir da listagem actual da `main` e do histórico remoto. Contém 383 linhas de reconciliação: 341 migrations locais e 42 entradas exclusivamente remotas. O inventário local contém 341 ficheiros SQL; o histórico remoto contém 273 entradas. Classificação de identidade:

| Classificação | Registos |
|---|---:|
| Versão e nome exactos | 108 |
| Mesmo nome, versão diferente | 120 |
| Local sem correspondência por versão/nome | 112 |
| Versão correspondente, nome diferente | 1 |
| (incluídos nos 112 LOCAL_ONLY) Ficheiros legados sem timestamp de 14 dígitos | 7 |
| Nome/versão remoto sem ficheiro local correspondente | 42 |
| **Total** | **383** |

As classificações são identidades de ledger/ficheiro, não estados funcionais. Os 112 LOCAL_ONLY não são automaticamente pendentes; os 120 SAME_NAME_DIFFERENT_VERSION não são automaticamente equivalentes. A coluna `effect_status` identifica explicitamente as linhas cuja equivalência funcional ainda não foi demonstrada; apenas B8-T05, B6, RLS forward-only, B8-T11 e F349 têm estado de efeito actualizado com prova directa nesta revisão. Assim, a matriz está completa ao nível de identidade, mas a reconciliação semântica de todas as migrations ainda não está fechada.

## 2. Reconciliações por efeito com prova directa

| Migration / bloco | Histórico remoto | Efeito no catálogo remoto | Classificação operacional |
|---|---|---|---|
| B8-T05 20261219100204–20261219150000 (6) | Ausente | RPCs de decisão/conclusão, tabela de entregas e validade da proposta ausentes; dependências-base presentes | **Pendente confirmado**; E2E isolado aprovado |
| B6 20261221100000–20261221220000 (13) | Ausente | Comprovativos, guardas, triggers/índices e RPCs ausentes; escrita directa service_role ainda presente | **Pendente confirmado**; E2E financeiro isolado aprovado |
| B8-T11 20261216171500 | Ausente | A função/trigger remota já regista o estado inicial em INSERT | **Efeito funcional presente**; não reaplicar nem inserir versão manualmente |
| F349 20261124102553 | Versão remota equivalente com nome/timestamp diferente | Tabela, trigger, RPC e coluna account_status confirmados; full_name continua editável sem account_status | **Efeito funcional presente**; não reparar apenas por diferença textual |
| B8 private partner grants RLS 20261217190000 | Ausente | private.partner_access_grants existe, RLS desligado, zero políticas e sem DML directo para anon/authenticated | **Efeito pendente de defesa adicional**, mas versão antiga face à cabeça remota; requer migration forward-only e não replay |
| B8-T05 base F372/F365 | Versões-base registadas | Dependências e trigger de histórico presentes | **Base confirmada**; não reaplicar migrations-base |

## 3. B6 — âncoras de reescrita verificadas

As cinco âncoras de SQL exigidas pelas migrations B6.3–B6.6 e B6.11 foram encontradas exactamente nas definições remotas actuais:

- admin_confirm_partner_bank_transfer(uuid,text);
- admin_issue_partner_ad_payment(uuid,text,numeric);
- admin_cancel_partner_ad_campaign(uuid,text,text) — duas âncoras;
- confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb).

A consulta read-only também confirmou zero grupos duplicados de estornos nos três tipos abrangidos e ausência de registos nas tabelas financeiras consultadas. Esta ausência reduz os pré-requisitos de limpeza, mas não substitui o preflight imediatamente antes da mudança.

## 4. B8-T05 — dependências e ordem

A cabeça remota 20261219100203 precede a primeira versão B8-T05 20261219100204. As dependências de service_requests, histórico, atribuição, empresas, membros e notificações existem. O estado inicial já é registado pelo trigger actual.

A sequência B8-T05 tem de ser aplicada antes das versões B6 de 21/12. Não executar B6 primeiro e depois tentar aplicar versões B8-T05 mais antigas.

## 5. Pendências de reconciliação semântica global

A lista integral de 383 linhas está classificada no CSV. Continuam sem prova individual suficiente de efeito:
- os restantes ficheiros LOCAL_ONLY, incluindo migrations históricas e alterações que podem ter sido consolidadas;
- os restantes SAME_NAME_DIFFERENT_VERSION;
- as entradas REMOTE_NAME_ABSENT_LOCALLY;
- os sete ficheiros legados sem timestamp.

Para cada candidato, a revisão deve comparar assinatura e corpo de funções, colunas, defaults, constraints, índices, triggers, RLS, expressões de políticas, grants, Storage e efeitos de dados. A classificação final deve ser uma de: equivalente confirmado, parcialmente representado, consolidado, supersedido, pendente confirmado, remoto sem fonte local ou não resolvido.

## 6. Regras de segurança

- Não executar supabase db push, --include-all ou replay global enquanto existirem divergências.
- Não executar supabase migration repair nem editar supabase_migrations.schema_migrations por heurística.
- Não aplicar migrations com timestamp anterior à cabeça remota sem análise de dependências e plano forward-only.
- Não marcar uma migration como aplicada apenas porque os nomes coincidem.
- Cada pacote deve ter preflight, postflight, CI no SHA final, backup recuperável, recuperação e autorização explícita.

**Conclusão:** a reconciliação de identidade está integralmente actualizada para os 341 ficheiros locais e 273 registos remotos; os 20 itens do pacote B8-T05/B6/RLS estão confirmados como ausentes no remoto. A equivalência semântica dos restantes grupos ainda exige comparação objecto a objecto; não se pode marcar o histórico como integralmente reconciliado nem executar repair por heurística.
