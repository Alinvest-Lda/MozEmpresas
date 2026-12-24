# Administração do MozEmpresas — RBAC e parceiros geridos internamente

**Estado:** implementado na `main` e validado por CI integral em 24/12/2026.

## Decisão de produto

A entidade Parceiro deixou de ser um tenant SaaS. Não tem registo autónomo, login, workspace, utilizadores, convites, dashboard ou permissões próprias. A entidade, os contactos, contratos, campanhas, benefícios, dossiers, relatórios, pagamentos e histórico são operados pela equipa MozEmpresas.

A página pública `/parceiros` é informativa e encaminha organizações para os contactos institucionais. Não é um portal de autenticação.

## Níveis internos

| Role técnico | Nome funcional | Âmbito |
|---|---|---|
| `super_admin` | Super Admin | Controlo integral, gestão de equipa/permissões e aprovações finais. |
| `system_admin` | Administrador do Sistema | Administração técnica da plataforma; sem liquidação comercial nem aprovação de exclusividade. |
| `operations_manager` | Gestor de Operações | Empresas, anúncios/ofertas e oportunidades operacionais. |
| `content_manager` | Gestor de Conteúdos | Conteúdos e publicações. |
| `commercial_manager` | Gestor Comercial | Operações comerciais e financeiras autorizadas. |
| `partnerships_manager` | Gestor de Parcerias | Cadastro, contactos, contratos em preparação, campanhas, dossiers, inteligência e relatórios de parceiros. |
| `intelligence_analyst` | Analista de Inteligência | Consulta de inteligência e analytics, sem escrita operacional. |
| `auditor` | Auditor / Consulta | Leitura de auditoria, parceiros e indicadores autorizados. |

Os papéis legados `admin`, `operator` e `support` permanecem reconhecíveis apenas para compatibilidade histórica e não concedem permissões implícitas.

## Acesso ao módulo de parceiros

- `partners.view`: consulta de entidades, contratos, campanhas, relatórios e documentos autorizados. `intelligence_analyst` e `auditor` têm consulta sem operações de escrita.
- `partners.manage`: manutenção institucional, contactos, contratos em preparação, campanhas, documentos, relatórios e benefícios permitidos.
- `commercial.manage`: acesso financeiro limitado a facturação, pagamentos, verificação e reconciliação. O Gestor Comercial não recebe `partners.manage`.
- `partners.contracts.approve` e `partners.exclusivity.approve`: aprovações finais reservadas ao Super Admin.
- A página de parceiros separa consulta, mutação institucional e operações financeiras; os formulários são apresentados conforme as permissões e as server actions voltam a validar cada acção.

## Limites de aprovação

- Gestor de Parcerias pode preparar e gerir contratos, mas não aprovar definitivamente contratos.
- Gestor de Parcerias não pode activar ou aprovar exclusividades.
- Apenas Super Admin pode gerir roles, alterar membros administrativos e conceder aprovações finais.
- System Admin não recebe `commercial.manage`.
- Gestor de Parcerias não pode gerir contas administrativas, conceder-se permissões, alterar políticas de segurança ou liquidar pagamentos.
- A autorização de cada operação é verificada no servidor por permissões explícitas, sem confiar em claims editáveis.

## Implementação

- Fundação RBAC e catálogo de permissões: `20261224040000_platform_admin_rbac_roles_and_permissions.sql`.
- Atribuição e auditoria de níveis internos: `20261224050000_admin_platform_staff_role_assignment.sql`.
- Retirada de portal externo: `20261224060000_retire_external_partner_portal.sql`.
- Políticas de back-office: `20261224070000_partner_backoffice_permission_policies.sql`.
- Alinhamento de RPCs e permissões: `20261224080000_partner_backoffice_rbac_alignment.sql`.
- Retirada do upload externo de comprovativos: `20261224081000_retire_partner_payment_proof_upload.sql`.
- Ciclo de vida dos benefícios e auditoria: `20261224082000_partner_entitlement_status_backoffice_rpc.sql`.
- Remoção de privilégios implícitos legados: `20261224083000_harden_legacy_platform_role_permissions.sql`.
- Normalização e bloqueio dos antigos modelos externos `SELF_SERVICE`/`HYBRID`: `20261224084000_retire_legacy_partner_operating_models.sql`.

## Verificação

CI integral no commit `d28abf7a5ef8021b6acaaced7377a16f6819a571`:
- 27/27 jobs E2E/migrações aprovados, incluindo matriz DB-backed de todos os oito papéis internos;
- 273 testes unitários aprovados e 4 ignorados;
- TypeScript, lint e build de produção aprovados;
- auditoria de dependências e cobertura das 28 migrações aprovadas.

## Dados e receitas preservados

Mantêm-se contratos, pagamentos, comprovativos históricos, campanhas, inventário, documentos, contactos, consentimentos, leads, relatórios e auditoria. Não reintroduzir subscrições SaaS, licenciamento de workspace, activação externa ou revenue-sharing automático.

## Segurança e release

A CI valida as alterações em ambiente isolado. Não aplicar migrações em produção nem publicar Vercel sem autorização expressa.
