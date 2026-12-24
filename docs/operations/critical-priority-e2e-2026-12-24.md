# Execução das prioridades críticas E2E — 24/12/2026

## Âmbito e salvaguardas

Auditoria e alterações exclusivamente na branch `main`. Nenhuma migração foi aplicada à base de dados de produção; nenhum deployment Vercel ou publicação de Edge Function foi executado. A aprovação HTTP autenticada de Super Admin permanece tratada como aceite pelo proprietário, sem afirmar execução técnica.

## Estado de partida confirmado

- HEAD de partida: `8e480fb9810fc97c18841f20705bce031ffdd8f3`.
- Ficheiros SQL locais: 356.
- Registos no ledger Supabase: 296.
- Correspondência exacta de versão e nome: 108.
- Mesmo nome com timestamp diferente: 143.
- Mesmo timestamp com nome diferente: 1.
- Ficheiros locais sem correspondência de versão/nome: 104.
- Registos remotos sem ficheiro local correspondente: 42.
- Última versão remota: `20261224025550_b8_t05_revoke_legacy_quote_response_rpc`.

O CSV `docs/migration-history-reconciliation-20261224.csv` contém a matriz actualizada. O ledger só armazena versão e nome; não é checksum do SQL. As linhas sem correspondência e as correspondências apenas por nome/timestamp continuam sem prova semântica e não devem ser corrigidas por `migration repair` ou replay heurístico. A documentação oficial do Supabase confirma que `migration repair` altera apenas o histórico e exige conhecimento prévio de que os efeitos reais já estão correctos.

## Prioridade crítica 1 — reconciliação de migrações

**Resultado: identidade reconciliada; semântica ainda parcialmente aberta.**

O snapshot foi actualizado com o ledger remoto real. Foram identificados três efeitos de publicidade ausentes na produção: a função `public.record_ad_delivery_event_f370` não existe e as migrações históricas F3.70, F3.78 e F4.10 não constam do ledger remoto. Como o ledger remoto já avançou para `20261224025550`, não se deve tentar aplicar essas migrações antigas com `--include-all`.

Foi criada a migração forward-only `20261224090000_repair_ad_delivery_event_writer_forward.sql`, que restaura a função com:
- validação de campanha activa, datas e correspondência campanha/superfície/slot;
- pares canónicos de superfície e posição;
- serialização e deduplicação de impressões;
- regra de clique após impressão;
- privilégios exclusivamente para `service_role`.

A migração é idempotente e foi adicionada ao CI para aplicação dupla em PostgreSQL isolado. A sua aplicação em produção permanece pendente de autorização explícita.

## Prioridade crítica 2 — esquema e governação Parceiros

**Resultado: divergência de produção comprovada; sequência de CI reforçada.**

A base de dados de produção não contém a tabela `public.platform_role_permissions`, mantém `partner_accounts.portal_enabled` e mantém `partner_ad_products.credit_price`. Isto demonstra que a governação administrativa da `main` ainda não foi consolidada em produção.

As migrações `20261224040000` a `20261224084000` são posteriores à última versão do ledger remoto e estão ordenadas para a próxima tranche de publicação. A migração `20261224081000_retire_partner_payment_proof_upload.sql` foi adicionada explicitamente ao job E2E, com fixture e verificações para:
- remover a função e políticas de submissão externa de comprovativos;
- retirar a leitura do proprietário externo das ordens históricas;
- manter leitura apenas Super Admin;
- preservar as ordens e evidências históricas.

A matriz RBAC e o teste de governação já cobrem os oito papéis internos e as fronteiras de aprovação/finanças.

## Prioridade crítica 3 — publicidade e erros HTTP 500

**Resultado: causa estrutural concreta identificada e correcção preparada; confirmação pós-produção pendente.**

A rota `POST /api/ads/decision` invoca `record_ad_delivery_event_f370` após seleccionar uma campanha. A função estava ausente no catálogo de produção, embora o código dependesse dela. A nova migração forward-only restaura o contrato esperado sem expor execução a `anon` ou `authenticated`.

O job `advertising-event-atomicity` passa a aplicar a migração nova duas vezes e a testar:
- privilégios server-only;
- campanhas activas e expiradas;
- pares de superfície/posição;
- impressão antes do clique;
- deduplicação;
- atribuição anónima/autenticada;
- execução através de `service_role`.

Os 50 grupos HTTP 500 observados anteriormente não podem ser todos atribuídos retroactivamente a esta função sem logs detalhados. A confirmação definitiva exige publicar a migração e observar chamadas reais da rota. Nenhuma destas acções foi feita nesta execução.

## Prioridade crítica 4 — preparação de publicação

**Resultado: preparação e CI actualizados; publicação não executada.**

- O CI contém a migração forward-only e a verificação de prova histórica Parceiro.
- O script de cobertura de migrações foi actualizado de 28 para 30 entradas.
- A tranche administrativa mantém-se na ordem cronológica e com testes isolados.
- Não se executou `db push`, `migration repair`, alteração de ledger remoto, deployment Vercel ou publicação de Edge Functions.

## Critérios de saída

O bloco só pode ser declarado concluído quando:
1. CI verde no commit final;
2. preflight read-only confirmar a compatibilidade da tranche exacta;
3. existir autorização explícita para a aplicação das migrações e publicação;
4. postflight confirmar função publicitária, RBAC Parceiro, políticas, dados históricos e ausência dos antigos fluxos externos;
5. smoke tests de publicidade e backoffice forem executados na versão publicada.

## Resultado E2E confirmado

- Commit validado: `c088624d8cfa3313b7f030dbcef5cf270570552d`.
- Execução CI: `51542517117` — **28/28 jobs concluídos com sucesso**.
- Testes unitários: **273 aprovados, 4 ignorados**; 44 ficheiros aprovados e 1 ficheiro ignorado.
- Cobertura de migrações: **30/30 entradas verificadas**.
- TypeScript, lint, auditoria de dependências e build de produção: aprovados.
- `advertising-event-atomicity`: aprovado, incluindo aplicação dupla da migração forward-only e execução como `service_role`.
- `platform-staff-governance-e2e`: aprovado, incluindo retirada da submissão de comprovativos, restrição de leitura histórica ao Super Admin e preservação de ordens.

**Estado actual:** as quatro frentes críticas têm correcção/cobertura técnica validada em CI. A reconciliação semântica de todo o histórico ainda não está concluída. Produção permanece deliberadamente inalterada: a função publicitária continua ausente, a tabela RBAC continua ausente e os campos do portal Parceiro antigo continuam presentes até à aplicação autorizada da tranche forward-only.
