# MozEmpresas

Plataforma digital para descoberta de empresas, produtos e serviços em Moçambique, com directório empresarial, marketplace, serviços MozEmpresas, publicidade e uma área dedicada a parceiros estratégicos.

## Estado actual

**Base funcional em evolução; fecho de lógica de negócio ainda em curso.** A existência de páginas, acções, migrações ou deployments não é considerada prova suficiente de conclusão funcional.

A matriz de fecho funcional e regras de negócio é a referência de trabalho para esta etapa:
- [Matriz de fecho funcional](docs/functional-closure-matrix.md)
- [Programa canónico de fecho em bulk (25/11)](docs/bulk-closure-program-2026-11-25.md)
- [Inventário de estados e transições](docs/business-state-transition-inventory.md)
- [Achados do esquema activo e Security Advisor (2026-10-29)](docs/functional-closure-live-findings-2026-10-29.md)
- [Achados de autorização e convites de Parceiros (2026-10-31)](docs/partner-authorization-findings-2026-10-31.md)
- [Estado de implementação](docs/architecture/implementation-status.md)
- [Contrato do módulo de Parceiros](docs/architecture/partner-module.md)
- [Roadmap P1](docs/P1-ROADMAP.md)
- [Roadmap P2 — qualidade e robustez](docs/P2-ROADMAP.md)
- [Fase 2 — módulos operacionais](docs/phase-2-operational-modules-2026-11-10.md)
- [Contrato de aprovação de compras de créditos](docs/architecture/credit-purchase-approval.md)
- [Disciplina de marcos e publicação](docs/release-milestones.md)
- [Reconciliação read-only de Storage e anexos (07/12)](docs/b8-storage-live-reconciliation-2026-12-07.md)
- [Auditoria read-only de RPCs privilegiadas e grants (07/12)](docs/b8-rpc-privilege-audit-2026-12-07.md)
- [Revisão complementar das 27 funções SECURITY DEFINER não administrativas (07/12)](docs/b8-nonadmin-definer-review-2026-12-07.md)
- [Reconciliação do histórico de migrações Supabase (07/12)](docs/supabase-migration-history-reconciliation-2026-12-07.md)

## Stack

- Next.js, React e TypeScript
- Supabase SSR / PostgreSQL
- Row Level Security (RLS)
- Arquitectura modular monolith

## Áreas presentes no repositório

- Landing page e navegação pública
- Directório empresarial e perfis públicos
- Marketplace de produtos e serviços
- Autenticação, dashboard e gestão de empresas/acessos
- Catálogo e pedidos de serviços MozEmpresas
- Publicidade, campanhas, eventos e produtos publicitários
- Créditos, pedidos de compra e registos financeiros
- Oportunidades e candidaturas associadas ao módulo de parceiros
- Acesso dedicado de parceiros, com convite/activação
- Super Admin, moderação, suporte e notificações
- Migrações PostgreSQL, políticas RLS e testes unitários de regras seleccionadas

A presença destas áreas no código **não significa que todos os percursos estejam fechados ou validados em produção**. Consultar a matriz para conhecer o estado, os riscos e os critérios de aceitação por módulo.

## Regras de execução do projecto

- Preservar o produto sem reintroduzir o módulo Concursos.
- Executar o fecho actual na branch dedicada `closure/m1-b8`; não desenvolver directamente na `main` durante M1.
- Não integrar a branch de fecho na `main` antes da aprovação explícita do marco correspondente.
- Não efectuar deployments intermédios. A publicação só pode ocorrer num marco aprovado, com CI verde e gate de release cumprido.
- Não criar, alterar ou reutilizar o marcador `.vercel-release` durante o trabalho normal; esse marcador é reservado à publicação de um marco autorizado.
- Não executar migrações em produção, reparar o histórico de migrações ou alterar políticas RLS sem reconciliação do esquema, plano explícito e autorização.
- Não apresentar pagamentos pendentes/manuais como pagamentos reais confirmados.
- Manter compatibilidade com PostgreSQL independente.
- Distinguir CI/build, testes unitários, testes de integração, smoke tests e validação em produção.
- Actualizar a documentação de estado apenas com evidência reproduzível.
