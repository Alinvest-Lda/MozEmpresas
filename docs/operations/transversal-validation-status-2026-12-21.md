# Revalidação transversal — B6, B8-T05 e módulos dependentes

**Data de referência:** 21/12/2026  
**Branch:** `main`  
**Escopo:** evidência CI, dependências funcionais e gaps que impedem declarar o fecho E2E de produção.

## 1. Cobertura automatizada existente

O workflow CI tem 24 jobs na revisão actual. A cobertura observada inclui:

| Domínio | Jobs / verificações |
|---|---|
| Base técnica | `validate`: testes, TypeScript, lint, dependências e build |
| Segurança e migrations | `migration-hardening`: SECURITY DEFINER/search_path, RLS, convites, governança de membros, contexto Parceiro, privilégios e fluxos públicos |
| Empresas | Criação/actualização atómica, associação do proprietário, arquivo/restauro, limites de recursos secundários |
| Oportunidades | Ciclo do proprietário, ciclo Parceiro owner-only, submissões e transições |
| Serviços | Histórico, decisão do solicitante, atribuição, início pelo responsável, entrega e validade de proposta |
| Créditos/carteira | Estornos, origem do movimento, imutabilidade do ledger, saldo por RPC e compra de créditos |
| Parceiros/pagamentos | Comprovativos privados, guards de estorno, ciclo de pagamento e tentativas M-Pesa |
| Publicidade | Inventário, elegibilidade, activação, expiração, transferência bancária, eventos e notificações |
| Media privada | RLS e integração HTTP de Storage |

A execução CI `50830613258` concluiu **23/23 jobs com sucesso** no commit `6873031798eb93b68fddc5e67575896185b85b69`. Isto valida os testes existentes nesse SHA em PostgreSQL isolado e no build da aplicação; não prova que as migrations estejam activas em produção.

## 2. Relações e dependências revalidadas

- **B8-T05 → Serviços:** as RPCs da aplicação dependem das seis migrations B8-T05. O catálogo remoto confirma que as RPCs e a tabela de entregas ainda não existem; a funcionalidade está preparada no código, mas não operacional em produção.
- **B6 → Créditos/carteira:** as rotas de compra dependem das RPCs B6.11/B6.12 e da protecção do ledger/carteira B6.8–B6.10. Os testes isolados passaram; as permissões remotas continuam por endurecer.
- **B6 → Publicidade Parceiro:** confirmação de transferência e estorno dependem de comprovativo válido, reconciliação do pagamento e idempotência. As cinco âncoras de reescrita SQL foram confirmadas no corpo das RPCs remotas.
- **B8 → Empresas/Marketplace:** os guards de negócio arquivado, operações atómicas e ciclo de oportunidades são cobertos por jobs separados; a sua compatibilidade final com a base remota depende da reconciliação das migrations históricas.
- **B8-T05 → Histórico/notificações:** a função base de histórico inicial já está activa no remoto. A tranche T05 substitui-a e tem de preservar o registo inicial e a captura não bloqueante de falhas de notificação; a nova postflight verifica esses invariantes.

## 3. Gaps de validação transversal

1. **Isolamento de duas organizações Parceiro:** existe um teste E2E isolado (scripts/ci/setup-partner-read-rpcs-e2e.sql + scripts/ci/verify-partner-read-rpcs-e2e.sql) que cria duas organizações, duas identidades autenticadas, campanhas, métricas, catálogo e direitos distintos e invoca as seis RPCs sob cada identidade. O job `partner-read-rpcs-tenant-isolation` concluiu com sucesso na execução `50844026511`: duas organizações e duas identidades foram testadas nas seis RPCs, incluindo métricas e elegibilidade de créditos. A execução global fechou 24/24 jobs com sucesso. O teste estrutural confirma que utilizadores activos resolvem para contas A/B distintas e papéis correctos. A consulta read-only ao catálogo confirmou também que as seis RPCs de leitura aplicam o escopo de conta esperado (membros, perfil, métricas, campanhas, direitos e elegibilidade de créditos no catálogo). A reauditoria de privilégios confirmou 141 funções `SECURITY DEFINER`, todas com `search_path` explícito; 83 são executáveis por `authenticated` (80 públicas e três privadas), nenhuma por `anon`, e as 46 funções públicas com nome `admin_*` expostas a `authenticated` têm referências estáticas a identidade e papel de plataforma. O script de regressão foi executado directamente no remoto e passou. O teste é executado no job partner-read-rpcs-tenant-isolation; não há uma segunda fixture paralela.
2. **Operação real pós-release:** não há ainda smoke test autenticado contra as novas RPCs B6/B8-T05 em produção, porque as migrations continuam ausentes. O pedido actual autoriza o fecho da tranche; a execução CI final passou, mas o proprietário confirmou que não existe backup/PITR recuperável anterior à tranche. A aplicação das 20 migrations permanece bloqueada até existir mecanismo de recuperação verificado.
3. **Gateway e reconciliação externa:** os testes SQL simulam estados e callbacks; não substituem validação real de iniciação e consulta de estado no Sandbox, nem confirmação externa de valor liquidado.
4. **Auth:** a protecção contra passwords comprometidas permanece desactivada e depende de configuração/plano.
5. **Histórico de migrations:** a correspondência por nome/versão não fecha os 112 registos LOCAL_ONLY (incluindo sete ficheiros legados), 120 SAME_NAME_DIFFERENT_VERSION, um SAME_VERSION_DIFFERENT_NAME e 42 entradas REMOTE_ONLY. A matriz CSV foi regenerada com os 341 ficheiros locais e 273 entradas remotas; a identidade está classificada, mas a equivalência semântica de todos os efeitos permanece aberta. Cada grupo requer prova por objectos/efeitos e classificação de consolidado, supersedido ou pendente.

## 4. CI e falhas de infraestrutura

- `50830613258`: 23/23 sucesso.
- `50830601647`: um job falhou na inicialização do PostgreSQL por `Data limit exceeded` no registry ECR; os jobs B6/B8-T05 e validação principal passaram.
- `50830720092`: um job falhou pela mesma limitação do registry durante inicialização do PostgreSQL; os jobs B6/B8-T05 concluídos nesse run passaram.
- Os commits de migration forward-only, CI, postflight e teste de contexto A/B têm de ser confirmados no SHA final antes de qualquer release. O pedido actual é tratado como autorização para concluir a libertação B8-T05 + B6 + RLS forward-only, sem autorizar alterações fora desse âmbito. A execução CI do SHA final permanece como gate obrigatório. A verificação SQL de segurança foi executada directamente no remoto e passou. O job E2E multi-tenant passou na execução `50844026511` (24/24 jobs globais).

Falhas de pull de imagem são falhas de infraestrutura, não falhas de teste funcional. Não devem ser apresentadas como aprovação integral, nem confundidas com falhas de código.

## 5. Decisão

A cobertura automatizada é ampla. Os fluxos B6/B8-T05 têm testes isolados em CI, e a prova multi-organização das seis RPCs já está codificada, mas o job actual aguarda execução. O fecho transversal continua condicionado por:
- reconciliação semântica das migrations históricas, incluindo 92 LOCAL_ONLY ainda sem prova semântica individual, 119 SAME_NAME_DIFFERENT_VERSION sem prova individual e 42 entradas REMOTE_ONLY sem SQL-fonte local;
- backup/PITR recuperável anterior à tranche B8-T05 + B6 + RLS forward-only;
- smoke tests após aplicação autorizada;
- validação externa do ciclo de pagamentos;
- configuração Auth e revisão selectiva dos advisories.

Nenhuma operação de produção foi executada nesta revalidação.


## 6. Actualização após execução CI e confirmação do proprietário

- Execução `50844026511`, commit `c38efa1b906b8fbc5768cb447e788cb724a6513e`: **24/24 jobs concluídos com sucesso**, incluindo `partner-read-rpcs-tenant-isolation` e `validate` (testes, typecheck, lint e build).
- O E2E A/B confirmou que cada identidade só recebe membros, perfil, campanhas, métricas e direitos da própria organização; o catálogo partilhado calcula a elegibilidade de créditos separadamente por conta.
- A verificação read-only do catálogo remoto confirmou que as seis RPCs continuam executáveis por `authenticated` e não executáveis por `anon`.
- O proprietário confirmou que **não existe backup/PITR recuperável anterior à aplicação das 20 migrations**. Portanto, não aplicar a tranche em produção. O runbook deve permanecer bloqueado até se estabelecer e verificar uma via de recuperação apropriada.
- Nenhuma migration, escrita de dados ou deploy foi executado em produção.
