# MozEmpresas — gestão institucional de parceiros

**Estado:** arquitectura actual. O antigo módulo SaaS de parceiro foi retirado e substituído por gestão institucional interna.

## 1. Modelo de produto

Parceiro é uma organização com uma relação institucional, comercial ou estratégica com o MozEmpresas. Não é um tenant SaaS.

A organização não tem login, workspace, dashboard, utilizadores, convites, memberships operacionais ou gestão autónoma da conta. A equipa MozEmpresas mantém os dados e acompanha a relação através do back-office interno.

## 2. Presença pública

A página pública `/parceiros` explica a proposta institucional e encaminha organizações para os contactos do MozEmpresas. Não oferece autenticação nem acesso a uma área privada.

A presença pública de uma organização, quando aplicável, e os fluxos públicos partilhados continuam sujeitos às regras gerais do directório, oportunidades, produtos e serviços.

## 3. Gestão interna

A área central é `/dashboard/admin/parceiros/gestao`, complementada por:
- `/dashboard/admin/parceiros/controlo`: execução, continuidade e planos de acção;
- `/dashboard/admin/parceiros/reconciliacao`: reconciliação operacional e financeira;
- `/dashboard/admin/publicidade`: gestão de campanhas e inventário publicitário;
- `/dashboard/admin/usuarios`: gestão dos membros internos e níveis de acesso.

Os contactos de parceiros são registos institucionais, não utilizadores autenticáveis.

## 4. Âmbitos funcionais preservados

- Cadastro e estado da organização.
- Contactos institucionais e histórico de relacionamento.
- Contratos, aprovações e renovações.
- Ordens de execução, responsáveis e prazos.
- Campanhas publicitárias e inventário contratado.
- Benefícios e exclusividades, com aprovação separada.
- Documentos privados, versões, consentimentos e auditoria de downloads.
- Relatórios e evidências de entrega.
- Pagamentos, facturas, transferências e reconciliação.
- Oportunidades públicas e candidaturas através dos fluxos comuns da plataforma.
- Inteligência e indicadores calculados a partir de dados existentes.

Não apresentar métricas sem fonte de dados verificável. Distinguir dados observados, métricas calculadas e interpretações.

## 5. Níveis de acesso internos

| Papel | Responsabilidade principal |
|---|---|
| `super_admin` | Controlo integral, equipa, aprovações finais e configurações críticas. |
| `system_admin` | Administração técnica da plataforma, sem liquidação comercial ou aprovação de exclusividade. |
| `operations_manager` | Operações de empresas, ofertas e oportunidades. |
| `content_manager` | Conteúdos e publicações. |
| `commercial_manager` | Gestão comercial e financeira, incluindo liquidação e reconciliação autorizadas. |
| `partnerships_manager` | Cadastro, contactos, contratos em preparação, campanhas, relatórios e acompanhamento institucional; sem aprovação final de contratos/exclusividade ou liquidação financeira. |
| `intelligence_analyst` | Consulta de inteligência e analytics. |
| `auditor` | Consulta de auditoria e indicadores autorizados. |

Os papéis legados `admin`, `operator` e `support` não conferem permissões implícitas. A autorização é baseada em permissões explícitas na base de dados, não em claims editáveis pelo utilizador.

### Separação de permissões

A consulta é controlada por `partners.view`; a manutenção institucional por `partners.manage`; e facturação, pagamentos e reconciliação por `commercial.manage`. O Gestor Comercial pode consultar dados necessários à actividade financeira sem receber poderes de gestão institucional. Analistas de inteligência e auditores têm consulta sem escrita. Aprovações de contratos e exclusividades permanecem separadas e reservadas ao Super Admin.

## 6. Histórico e dados antigos

As memberships e concessões de acesso ao portal externo foram desactivadas/revogadas. Os registos técnicos históricos são preservados sem capacidade de autenticação ou reutilização de tokens.

Não apagar contratos, contactos, campanhas, documentos, consentimentos, leads, pagamentos, comprovativos, eventos de auditoria ou histórico de relacionamento por causa da retirada do portal.

## 7. Receitas e limites comerciais

Mantêm-se contratos institucionais, publicidade, serviços, inteligência e exclusividades formalmente aprovadas. Não reintroduzir subscrições SaaS, licenciamento de workspace, activação de contas externas ou revenue-sharing automático.

Contratos, receitas, leads, inventários e exclusividades do MozEmpresas e de Finance & Intelligence devem manter segregação própria.

## 8. Segurança e release

A autorização de execução é verificada no servidor através de `has_platform_permission`, RPCs protegidas, RLS e acções administrativas auditadas.

As migrações de retirada e RBAC, incluindo `20261224084000_retire_legacy_partner_operating_models.sql` (normalização de `SELF_SERVICE`/`HYBRID` para `MANAGED` e restrição dos modelos permitidos), estão cobertas pela CI. Não aplicar migrações em produção nem publicar Vercel sem autorização expressa.
