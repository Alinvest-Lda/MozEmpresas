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

### Estruturas sem uso na aplicação

Dependências verificadas no código, nas Edge Functions e, na base de dados actualizada, em funções, regras de acesso, vistas, chaves estrangeiras, gatilhos e tarefas agendadas.

| Estrutura | Dependências | Decisão |
|---|---|---|
| `home_ad_slots()` | Nenhuma; substituída pela entrega de publicidade actual | **Retirada** em `20270102110000` |
| `respond_to_service_request_quote()` | Nenhuma; substituída por `respond_to_service_request()` | **Retirada** |
| `update_own_opportunity_application_submission()` | Nenhuma; a candidatura é actualizada ao reenviar | **Retirada** |
| `record_mpesa_platform_service_failure()` | Nenhuma; as falhas passam pelo circuito actual | **Retirada** |
| `admin_link_partner_business()` | Nenhuma; pertencia ao portal | **Retirada** |
| Vista `public_profiles` | Nenhuma; substituída pelos perfis públicos por escolha | **Retirada** (não guarda dados) |
| `partner_account_members` | Quatro funções em uso | Preservar: histórico de acessos |
| `partner_document_access_audit` | Registo imutável | Preservar: auditoria |
| `ad_impressions`, `ad_interest_events` | Nenhuma | Retirar se estiverem vazias; preservar como histórico se tiverem registos |
| `ad_product_target_options`, `business_role_permissions`, `listing_categories` | Nenhuma; só leitura por regra de acesso | Retirar se estiverem vazias; rever o conteúdo se tiverem registos |

A auditoria de produção indica, para cada tabela, se está vazia ou tem registos, sem mostrar quantidades. A retirada das que estiverem vazias é uma migração posterior.

## Estado por milestone

| Milestone | Feito e testado | Falta |
|---|---|---|
| M1 Inventário | Rotas, menus, tabelas, funções e regras classificados, com dependências | Saber se cinco tabelas antigas têm registos; confirmar o dossier de concurso |
| M2 Remoção | Portal de parceiros, CRM autónomo, funções e vista sem uso; mensagens da página inicial e do rodapé | Tabelas vazias, depois da auditoria |
| M3 Navegação e pesquisa | Menus público e autenticado; pesquisa em cinco áreas, com filtro de localização; menu em tablets | Filtro por sector na pesquisa transversal (existe nos directórios) |
| M4 Rede e perfis | Perfil público por escolha, pesquisa por competência e localização, sugestões com o motivo | — |
| M5 Integração | Ofertas ↔ profissionais do fornecedor ↔ oportunidades, por competência; correspondência com o próprio perfil; pessoas nos guardados | — |
| M6 Relações | Relações da empresa, ligações e notas com lugar próprio; terminar uma ligação; histórico | — |
| M7 Validação | Testes de percurso, permissões e isolamento dos pontos acima | Auditoria e validação em produção; relatório de fecho |

## Como funciona a correspondência

- Perfis, ofertas e oportunidades indicam competências, escritas da mesma forma. É isso que os liga; não há um segundo sistema de candidaturas.
- A oferta mostra as pessoas do fornecedor e as oportunidades da área. A oportunidade mostra profissionais e ofertas com as competências pedidas.
- Só entram na correspondência pública os perfis publicados para toda a gente.
- As sugestões, só com conta, dizem o motivo e excluem quem já recebeu ou fez um pedido, seja qual for o resultado.

## Regras de privacidade

- «Utilizadores com conta» continua a significar só isso: nenhum perfil existente passa a público.
- O perfil público mostra nome, localização, função, apresentação, competências, experiência e empresa. Nunca mostra email, telefone ou ligações.
- A empresa só aparece enquanto a pessoa lhe pertence.
- Verificação: `scripts/ci/verify-ecosystem-realignment.sql` e `e2e/tests/network.spec.ts`.
