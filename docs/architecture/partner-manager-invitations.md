# Acesso de parceiros — modelo institucional vigente

**Estado:** fluxo externo de acesso definitivamente retirado. Este documento substitui integralmente as instruções antigas de convites, claims, memberships e portal.

## Decisão actual

A entidade Parceiro não é um tenant SaaS e não tem:
- registo autónomo, login ou activação de conta;
- portal, workspace ou dashboard externo;
- utilizadores, memberships activas, convites ou transferência de ownership;
- papéis externos como owner, manager, analyst ou viewer.

A relação com cada organização é gerida exclusivamente pela equipa interna do MozEmpresas, através de `/dashboard/admin/parceiros/gestao`.

## Contactos e acesso

Os contactos de uma organização Parceira são dados institucionais. Não são contas de utilizador e não recebem credenciais da plataforma.

Os níveis de acesso aplicam-se apenas à equipa interna do MozEmpresas. As permissões são verificadas no servidor pela função SQL `has_platform_permission` e pelos controlos de autorização das páginas, server actions, RPCs e políticas RLS.

## Histórico preservado

As tabelas de memberships e de concessões de acesso foram desactivadas/revogadas e mantidas apenas como histórico técnico, sem tokens reutilizáveis. Não reactivar os fluxos antigos nem associar registos históricos por inferência.

Os contratos, contactos, campanhas, oportunidades públicas, documentos, relatórios, consentimentos, pagamentos e registos de auditoria continuam preservados e são tratados nos módulos internos correspondentes.

## Implementação

- `20261224060000_retire_external_partner_portal.sql`: revogação e desactivação dos acessos externos.
- `20261224070000_partner_backoffice_permission_policies.sql`: políticas de back-office baseadas em permissões internas.
- `20261224080000_partner_backoffice_rbac_alignment.sql`: remoção de RPCs e campos exclusivos do portal.
- `20261224081000_retire_partner_payment_proof_upload.sql`: remoção do upload externo de comprovativos, preservando consulta histórica protegida.
- `20261224082000_partner_entitlement_status_backoffice_rpc.sql`: transições de benefícios no back-office com autorização e auditoria.
- `20261224083000_harden_legacy_platform_role_permissions.sql`: remoção de privilégios implícitos de papéis internos legados.
- `20261224084000_retire_legacy_partner_operating_models.sql`: conversão dos modelos antigos `SELF_SERVICE`/`HYBRID` para `MANAGED` e bloqueio da sua reintrodução.

**Regra de manutenção:** não reintroduzir portal, convites, claims, memberships operacionais ou qualquer subscrição/licenciamento de workspace. Qualquer necessidade futura de colaboração externa exige uma decisão de produto separada e não pode reutilizar automaticamente os fluxos retirados.
