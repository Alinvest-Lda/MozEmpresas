# Administração do MozEmpresas — RBAC e parceiros geridos internamente

**Estado:** primeira fundação de RBAC preparada em `main`; aplicação da migration e integração gradual dos módulos ainda pendentes.

## Decisão de produto

A entidade Parceiro deixa de ser um tenant SaaS. Não terá registo autónomo, login, workspace, utilizadores, convites, dashboard ou permissões próprias. A entidade, os contactos, contratos, campanhas, direitos, dossiers, relatórios e histórico continuam preservados e passam a ser operados pela equipa MozEmpresas.

O campo `partner_accounts.portal_enabled` deve permanecer falso para novas entidades. A desactivação dos acessos existentes será feita numa fase de migração controlada, depois de inventariar contas, memberships, convites, tokens e dependências. Não apagar dados históricos nem remover tabelas nesta fase.

## Níveis internos

| Role técnico | Nome funcional | Âmbito |
|---|---|---|
| `super_admin` | Super Admin | Controlo integral, gestão de equipa/permissões e aprovações finais. |
| `system_admin` | Administrador do Sistema | Operação transversal dos módulos, sem gestão de roles ou aprovações reservadas. |
| `operations_manager` | Gestor de Operações | Empresas, anúncios/ofertas e oportunidades operacionais. |
| `content_manager` | Gestor de Conteúdos | Conteúdos e publicações. |
| `commercial_manager` | Gestor Comercial | Empresas, actividade comercial e encaminhamentos atribuídos. |
| `partnerships_manager` | Gestor de Parcerias | Cadastro, contratos em preparação, campanhas, dossiers, inteligência e relatórios de parceiros. |
| `intelligence_analyst` | Analista de Inteligência | Consulta de inteligência e analytics, sem escrita operacional. |
| `auditor` | Auditor / Consulta | Leitura de auditoria, parceiros e indicadores autorizados. |

Os papéis legados `admin` e `operator` mantêm permissões de compatibilidade, mas não devem ser atribuídos a novos membros. A migração futura deve convertê-los para os papéis nomeados depois de rever os membros existentes.

## Limites de aprovação

- Gestor de Parcerias pode preparar e gerir contratos, mas não aprovar definitivamente contratos.
- Gestor de Parcerias pode preparar e gerir condições de exclusividade, mas não conceder a exclusividade final.
- Apenas Super Admin pode gerir roles, alterar membros administrativos, conceder aprovações finais ou alterar configurações críticas.
- Gestor de Parcerias não pode gerir contas administrativas, conceder-se permissões, alterar políticas de segurança ou eliminar definitivamente dados.
- Atribuições combinadas devem ser implementadas por permissões explícitas, sem elevar o colaborador a administrador global.

## Catálogo inicial de permissões

- Administração: `platform.dashboard.view`, `platform.users.view`, `platform.users.manage`, `platform.roles.manage`, `platform.audit.view`.
- Empresas: `businesses.view`, `businesses.manage`.
- Ofertas: `listings.view`, `listings.manage`.
- Oportunidades: `opportunities.view`, `opportunities.manage`.
- Conteúdos: `content.manage`.
- Comercial: `commercial.manage`.
- Parcerias: `partners.view`, `partners.manage`, `partners.contracts.manage`, `partners.contracts.approve`, `partners.exclusivity.manage`, `partners.exclusivity.approve`, `partners.campaigns.manage`, `partners.referrals.manage`, `partners.intelligence.view`, `partners.reports.manage`.
- Inteligência: `analytics.view`.
- Sistema: `system.settings.manage`.

As permissões de aprovação final constam do catálogo TypeScript, mas ficam reservadas ao Super Admin nesta primeira versão. A fonte de autorização de execução será a função SQL `has_platform_permission`, nunca claims editáveis pelo utilizador.

## Implementação em fases

1. **Fundação RBAC:** catálogo de permissões, papéis, função SQL fail-closed e testes unitários.
2. **Atribuição de funções:** interface Super Admin para atribuir papéis, justificar alterações, registar auditoria e revogar sessões quando necessário.
3. **Integração por módulo:** substituir gates Super Admin por permissões específicas nas páginas, server actions, RPCs e políticas RLS; manter os fluxos de aprovação reservados.
4. **Gestão de parceiros:** usar a área institucional existente como back-office central; atribuir gestor interno; contactos institucionais não são contas.
5. **Desactivação SaaS:** desligar login/convites/workspace externos, migrar memberships e dados sem perda, revogar sessões e remover rotas/RPCs externas depois de confirmar substitutos.
6. **Verificação:** testes negativos de escalada de privilégios, segregação por função, aprovação, auditoria, consentimento de dossiers e regressão dos fluxos públicos de empresas, ofertas e oportunidades.

## Receitas preservadas

Mantêm-se Strategic Partner, Exclusive Strategic Partner, assistência profissional e inteligência/estudos. Publicidade continua como inventário/oferta elegível para parceiros e empresas dos segmentos da plataforma, sem criar um novo modelo de subscrição SaaS. Não reintroduzir activação, programas, licenciamento de workspace ou revenue-sharing. Contratos, receitas, leads, inventários e exclusividades de MozEmpresas e Finance & Intelligence mantêm segregação própria.

## Segurança e release

A migration é aditiva e mantém os papéis antigos para compatibilidade. A função SQL verifica a membership activa no servidor, nega por omissão e não confia em `user_metadata`. A tabela de permissões não é directamente acessível a clientes. Esta migration deve ser validada em CI e integrada no processo normal de release; não aplicar directamente em produção nem publicar Vercel sem autorização expressa.
