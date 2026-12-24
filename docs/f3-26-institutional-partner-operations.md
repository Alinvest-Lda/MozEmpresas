# F3.26 — Modelo institucional e operação de parceiros

**Estado:** modelo interno vigente, alinhado com a retirada do portal SaaS em 24/12/2026.

## Princípio de negócio

Uma entidade Parceira representa uma organização com relação institucional, estratégica ou comercial com o MozEmpresas. Não é um tenant, uma conta de auto-serviço ou um utilizador.

Não existem modelos operacionais `HYBRID` ou `SELF_SERVICE` para acesso externo. A entidade não tem login, workspace, utilizadores, memberships activas, convites ou carteira autónoma. A relação é gerida pela equipa MozEmpresas no back-office.

## Fluxo operacional interno

1. **Registar entidade** em `/dashboard/admin/parceiros/gestao`, sem criar utilizador externo.
2. **Registar contactos institucionais** sem credenciais. Os contactos podem ser principais, de facturação ou destinatários de relatórios.
3. **Formalizar contrato** com código, tipo, valor, frequência de facturação, período e condições de pagamento.
4. **Registar pedido/execução** com origem `EMAIL`, `MEETING`, `CONTRACT`, `PHONE` ou `BACKOFFICE`; acompanhar estado, responsáveis e prazo.
5. **Criar campanha no back-office** em nome da entidade. Preços fixos do catálogo não podem ser substituídos; formatos sob proposta aceitam preço negociado. A criação respeita capacidade, duração, inventário e regras de liquidação.
6. **Emitir factura** ligada à entidade e, quando aplicável, ao contrato, execução ou campanha.
7. **Registar transferência bancária** e manter evidência, alocação, confirmação e reconciliação financeira.
8. **Gerir benefícios e exclusividades** com permissões distintas; a aprovação final de exclusividade fica reservada ao Super Admin.
9. **Gerir documentos e relatórios** no vault privado, com versões, consentimentos, auditoria de acesso e evidência de entrega.
10. **Acompanhar continuidade** através de renovações, planos de acção, desempenho factual e reconciliação operacional.

## Limites e integridade

- Contactos institucionais não são contas de utilizador.
- Não criar convites, claims, memberships operacionais ou sessões de parceiro.
- Não emitir novas cobranças através do antigo catálogo de créditos de parceiro.
- Preservar ordens de pagamento e comprovativos históricos, acessíveis apenas por rotas internas protegidas.
- Não confundir publicidade e serviços do MozEmpresas com produtos ou receitas de Finance & Intelligence.
- Não apresentar métricas sem fonte verificável.
- Toda a operação administrativa deve usar permissões internas, RLS/RPC e auditoria.

## Permissões por função

- `partners.view`: consulta de informação institucional e documentos autorizados.
- `partners.manage`: manutenção de entidades, contactos, contratos em preparação, campanhas, relatórios e benefícios permitidos.
- `commercial.manage`: facturação, pagamentos, verificação e reconciliação sem gestão institucional.
- `partners.contracts.approve` e `partners.exclusivity.approve`: aprovação final reservada ao Super Admin.
- Analista de Inteligência e Auditor têm consulta sem operações de escrita.

## Implementação e validação

A retirada do portal, a migração para o back-office e a eliminação dos antigos modelos `SELF_SERVICE`/`HYBRID` estão registadas nas migrações `20261224060000` a `20261224084000`. A CI integral no commit `d28abf7a5ef8021b6acaaced7377a16f6819a571` passou 27/27 jobs E2E, a matriz DB-backed dos oito papéis internos, 273 testes unitários (4 ignorados), TypeScript, lint, build, auditoria de dependências e cobertura das 28 migrações.

Não aplicar migrações em produção nem publicar Vercel sem autorização expressa.
