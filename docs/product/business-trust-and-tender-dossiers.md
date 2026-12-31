# Classificação institucional, verificação empresarial e dossiers por concurso

**Estado:** especificação funcional aprovada pelo responsável do produto em 28/12/2026.  
**Âmbito:** regras de back office, visibilidade pública, monetização dos estatutos e serviço de organização documental por requisição.  
**Princípio:** esta classificação não substitui nem altera a categoria sectorial da empresa.

## 1. Classificação especial de back office

As classificações especiais são tags independentes de `business_categories` e da actividade económica:

- `partner`
- `sponsor`
- `owner`
- `verified`
- `certified`

Servem para filtragem, elegibilidade comercial, regras de cobrança e apresentação pública. Uma empresa pode manter a sua categoria sectorial normal e receber uma ou mais tags especiais, desde que as regras de atribuição e exclusividade sejam respeitadas.

A implementação deve preferir uma relação normalizada entre empresa e tags, com origem, estado, datas de validade, actor de atribuição/revogação e evidência auditável. Não inserir estas tags na tabela de categorias sectoriais.

## 2. Visibilidade pública

Quando houver exposição pública de conteúdo pertencente a uma empresa:

| Tag | Exposição pública |
|---|---|
| `partner` | Mostrar distintivo/identificação Parceiro |
| `sponsor` | Mostrar distintivo/identificação Patrocinador |
| `verified` | Mostrar distintivo Empresa Verificada |
| `certified` | Mostrar distintivo Empresa Certificada |
| `owner` | Nunca mostrar o tag nem revelar publicamente este estatuto |

A apresentação deve depender do estado activo e válido da tag. Tags internas não devem ser expostas em APIs públicas, JSON-LD, metadados, filtros públicos ou respostas de pesquisa. A UI pública deve usar uma lista explícita de tags publicáveis, não serializar a lista interna completa.

## 3. Regras comerciais especiais

- Empresas com tag `partner`, `sponsor` ou `owner` não pagam pela configuração de serviços MozEmpresas.
- O operador da relação Parceiro trabalha em regime offline; não deve existir cobrança de login, workspace, licença, activação ou operação ao utilizador Parceiro.
- A gratuidade de configuração não apaga cobranças históricas nem isenta automaticamente compras independentes, publicidade, contratos, serviços executados ou obrigações financeiras que tenham função operacional.
- A elegibilidade gratuita deve ser calculada no servidor, não apenas escondida na interface.
- Se uma empresa tiver simultaneamente uma tag gratuita e uma tag paga, prevalece a regra gratuita para configuração de serviços. O serviço de dossier por concurso continua a ser uma requisição independente e paga, salvo regra comercial futura explícita.

## 4. Estatuto Empresa Verificada

O estatuto `verified` é pago e exige:

1. Requisição de verificação pela empresa.
2. Pagamento confirmado por moeda do sistema ou canal directo suportado pelo catálogo.
3. Submissão dos documentos legais normalmente exigidos para identificar e validar uma empresa.
4. Revisão administrativa dos documentos.
5. Aprovação explícita antes de activar a tag pública.

O pagamento não concede aprovação automática. A submissão incompleta, rejeição, expiração ou revogação não pode manter o distintivo público activo. A evidência documental deve permanecer privada e sujeita a permissões restritas.

## 5. Estatuto Empresa Certificada

O estatuto `certified` é pago e exige:

1. Requisição e pagamento confirmado.
2. Validação dos documentos legais da empresa, como na verificação.
3. Submissão de certificações relevantes para o mercado, por exemplo ISO ou outras certificações reconhecidas.
4. Verificação de emissor, âmbito, entidade certificada, validade e evidência documental.
5. Aprovação administrativa explícita antes de activar a tag pública.

A certificação não deve ser inferida apenas pelo nome do ficheiro ou por declaração livre. O back office deve registar tipo de certificação, entidade emissora, âmbito, referência, data de emissão e validade quando aplicável. Não apresentar o MozEmpresas como entidade certificadora; o estatuto significa que a evidência foi revista pela plataforma.

## 6. Serviço de organização de dossier para concursos

O serviço é disponibilizado a empresas com estatuto activo `verified` ou `certified`. Não reintroduz o antigo módulo de Concursos, nem cria uma plataforma de publicação, gestão ou candidatura a concursos.

Cada dossier corresponde a uma requisição individual associada a um concurso identificado pelo cliente:

1. Empresa elegível inicia uma requisição.
2. Indica o concurso e fornece o anúncio/termos de referência e os requisitos/documentos disponíveis.
3. O sistema cria uma checklist específica a partir dos requisitos desse concurso.
4. A empresa fornece ou selecciona documentos autorizados do seu arquivo.
5. O serviço organiza os documentos, identifica lacunas e prepara o dossier solicitado.
6. A equipa responsável revê e entrega o dossier.
7. A requisição fecha com histórico, ficheiros entregues e registo financeiro.

Cada dossier é cobrado separadamente:
- por moedas/créditos do sistema, com débito atómico e idempotente; ou
- por pagamento directo através dos canais de pagamento já suportados, só avançando após confirmação reconciliada.

Não assumir que a taxa do estatuto inclui dossiers. Não reutilizar um pagamento de estatuto para liquidar dossiers. Não criar preços fixos nesta especificação: os valores devem vir de catálogo/configuração comercial aprovada.

## 7. Estados e controlo financeiro

Estados sugeridos para pedidos de estatuto: `DRAFT`, `AWAITING_PAYMENT`, `DOCUMENTS_PENDING`, `UNDER_REVIEW`, `APPROVED`, `REJECTED`, `EXPIRED`, `REVOKED`.

Estados sugeridos para dossier: `DRAFT`, `AWAITING_PAYMENT`, `PAID`, `DOCUMENTS_PENDING`, `IN_PREPARATION`, `IN_REVIEW`, `DELIVERED`, `CANCELLED`.

A implementação deve:
- separar pedido, pagamento, revisão e estatuto efectivo;
- impedir activação por comprovativo ou pagamento pendente;
- aplicar idempotência a compras, débitos e confirmações;
- manter ledger e auditoria append-only;
- guardar referências de pagamento e reconciliar valor, moeda, método e entidade;
- definir compensação/reembolso para cancelamentos elegíveis;
- preservar o histórico financeiro e documental após expiração/revogação.

## 8. Segurança, privacidade e autorização

- Só membros autorizados da própria empresa podem submeter e consultar os seus documentos e pedidos.
- Apenas papéis internos com permissões explícitas podem rever, aprovar, rejeitar, revogar ou alterar preços/catálogo.
- Documentos legais, certificados, anúncios de concurso e dossiers são privados por defeito.
- A aprovação e revogação devem gerar eventos de auditoria com actor, motivo, objecto, estado anterior/novo e timestamp.
- O acesso a ficheiros deve usar Storage privado e URLs temporárias, nunca links públicos permanentes.
- A elegibilidade do dossier e as regras de gratuidade devem ser verificadas novamente no servidor no momento da requisição e do pagamento.

## 9. Dados e componentes a avaliar antes da implementação

A implementação deve primeiro reconciliar o esquema activo e o código existente para reutilizar, quando apropriado:
- catálogo e ordens de serviços;
- compra e consumo de créditos;
- pagamentos directos e ledger financeiro;
- Storage privado e auditoria documental;
- permissões de back office e notificações.

Não criar tabelas, RPCs, políticas ou migrações duplicadas se já existir estrutura equivalente. A classificação especial deve permanecer independente da taxonomia sectorial.

## 10. Critérios de aceitação

1. Tags especiais são filtráveis no back office sem alterar a categoria sectorial.
2. `owner` nunca aparece em qualquer resposta ou componente público.
3. `partner`, `sponsor`, `verified` e `certified` só aparecem publicamente quando activos e válidos.
4. Configuração de serviços para `partner`, `sponsor` e `owner` não gera checkout, débito de créditos ou cobrança.
5. Operadores Parceiro não precisam de login/workspace nem recebem cobranças de operação.
6. Verificação e certificação exigem pagamento confirmado e revisão documental antes da activação.
7. Certificação exige evidência legal e certificação de mercado validada.
8. Dossiers só podem ser requisitados por empresas elegíveis e cada dossier tem cobrança individual.
9. Débito em créditos e confirmação de pagamento directo são atómicos, reconciliados e idempotentes.
10. Testes negativos cobrem utilizadores de outra empresa, empresa sem estatuto, estatuto expirado/revogado, pagamento pendente, documentos inválidos e tentativa de expor `owner`.
11. Os fluxos obsoletos são retirados sem apagar contratos, pagamentos, campanhas, comprovativos, auditoria ou histórico institucional que continuem necessários.

## 11. Sequência de implementação

1. Inventariar os fluxos activos e a classificação actual da empresa; identificar estruturas reutilizáveis.
2. Implementar tags especiais e regras server-side de elegibilidade/gratuidade.
3. Implementar a exposição pública allowlisted e testes de não exposição de `owner`.
4. Implementar pedidos pagos de verificação/certificação, revisão documental e estados.
5. Implementar dossier por concurso como serviço sob requisição, com cobrança por créditos ou canais directos existentes.
6. Executar testes SQL/RLS, integração, autorização negativa, ledger e UI.
7. Remover apenas percursos comprovadamente sem função e actualizar a matriz de fecho.

Nenhuma migração de produção, publicação ou deploy é autorizada por esta especificação.
