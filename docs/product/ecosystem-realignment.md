# Saneamento e alinhamento do ecossistema

Inventário e destino de cada elemento, segundo o plano aprovado em 02/01/2027. Só se marca como feito o que está no código e foi testado.

## Inventário (M1)

| Elemento | Situação encontrada | Destino |
|---|---|---|
| Portal autónomo de parceiros: ecrãs, registo, convites | Já retirados; contas antigas são encaminhadas para fora | Manter o bloqueio |
| Portal de parceiros: 7 funções e 8 regras de acesso na base de dados | Sem uso na aplicação | **Retiradas** em `20270102100000` |
| Parceiros, contratos, campanhas, documentos, histórico de acessos | Em uso na gestão interna | Preservar |
| Página pública `/parceiros` e gestão interna | Coerentes com o modelo | Preservar |
| Concursos pagos: módulo, menus, pagamentos | Não existem | Nada a retirar |
| Tipos de oportunidade `TENDER`, `CONTEST` e outros antigos | Só para ler registos antigos; não se podem publicar | Preservar leitura |
| Dossier de concurso (verificação e dossiers) | Serviço documental para empresas verificadas; não publica nem vende concursos | Preservar; **confirmar com o proprietário** |
| CRM de contactos comerciais | Ecrã próprio, com funil de vendas | **Reformulado** em «Relações da empresa», dentro da Rede; registos preservados |
| Mensagens do formulário público | Caixa da equipa de apoio | Preservar |
| Rede profissional | Só com conta | **Alargada**: perfis públicos por escolha do titular |
| Pesquisa | Empresas, ofertas e oportunidades | **Alargada** a profissionais e conteúdos |

### Destino das capacidades do CRM

| Capacidade | Onde fica |
|---|---|
| Pessoas e organizações, responsável, notas, chamadas, reuniões, próximas acções | Rede → Relações da empresa (só a equipa da empresa) |
| Ligações entre pessoas e notas pessoais | Rede → Perfil e ligações (só o próprio) |
| Mensagens à equipa MozEmpresas | Caixa de contactos do backoffice |
| Relações institucionais | Gestão interna de parceiros |
| Funil (novo, qualificado, proposta…) | Retirado do ecrã; passa a «Em aberto», «Activa» ou «Encerrada». Os valores antigos continuam guardados |

### Sem uso na aplicação, por decidir

Nada disto é acessível pelos ecrãs. Não se apaga sem confirmar os dados em produção.

- Tabelas: `ad_product_target_options`, `ad_impressions`, `ad_interest_events`, `listing_categories`, `business_role_permissions`, `partner_document_access_audit`, `partner_account_members` (histórico de acessos), vista `public_profiles`.
- Funções: `home_ad_slots`, `respond_to_service_request_quote`, `update_own_opportunity_application_submission`, `record_mpesa_platform_service_failure`, `admin_link_partner_business`.

## Estado por milestone

| Milestone | Feito e testado | Falta |
|---|---|---|
| M1 Inventário | Rotas, menus, tabelas, funções e regras classificados | Decisão sobre o dossier de concurso e as tabelas sem uso |
| M2 Remoção | Portal de parceiros, CRM autónomo, menus | Estruturas sem uso, depois da decisão |
| M3 Navegação e pesquisa | Menus público e autenticado; pesquisa em cinco áreas; menu em tablets | Filtros por sector e localização dentro da pesquisa transversal |
| M4 Rede e perfis | Perfil público por escolha, página do profissional, pesquisa por competência e localização | Filtros separados e recomendações de pessoas |
| M5 Integração | Empresa ↔ profissionais; profissional → empresa, ofertas e oportunidades; pessoas nos guardados | Competências nas oportunidades; profissionais nas ofertas |
| M6 Relações | Relações da empresa, ligações e notas com lugar próprio | Desligar contactos já aceites; histórico relacional |
| M7 Validação | Testes de percurso, permissões e isolamento dos pontos acima | Auditoria final e relatório de fecho |

## Regras de privacidade

- «Utilizadores com conta» continua a significar só isso: nenhum perfil existente passa a público.
- O perfil público mostra nome, localização, função, apresentação, competências, experiência e empresa. Nunca mostra email, telefone ou ligações.
- A empresa só aparece enquanto a pessoa lhe pertence.
- Verificação: `scripts/ci/verify-ecosystem-realignment.sql` e `e2e/tests/network.spec.ts`.
