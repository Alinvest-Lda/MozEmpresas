# Passagem da base de dados a produção

**Estado:** pacote preparado e ensaiado; nada foi aplicado em produção. Cada execução em modo `apply` exige autorização expressa do proprietário.

Substitui o pacote de 20 migrações descrito em `b6-b8t05-integrated-release-runbook.md`: o registo de produção de 24/12/2026 mostra essas migrações já aplicadas com outras versões.

## O que será aplicado

- A lista exacta está em `scripts/release/manifest.tsv`: 81 migrações a aplicar e 57 a não aplicar, cada uma destas com o motivo. Uma migração nova que não esteja classificada faz falhar o CI.
- A auditoria de 02/01/2027 confirmou que 23 destas migrações já constam em produção com outras versões: não se repetem (`ONCE`), e ficam 58 por aplicar. Outras 5 podem ter sido aplicadas à mão e correm de qualquer forma no fim, sem efeito repetido (`REPEAT`). O CI ensaia os dois pontos de partida e exige o mesmo esquema final. A auditoria lista também os registos de produção que não existem no repositório. São dois: `20270101005947 mpesa_gateway_guide_alignment` e `20270101005954 request_role_from_current_claims_post_mpesa`, aplicados à mão a 01/01/2027; pelo nome, repetem o que o pacote volta a aplicar no fim.
- As migrações anteriores a 25/10/2026 não são repetidas: voltariam a pôr regras antigas sobre as actuais.
- `20261231200000_advertising_refund_and_inventory_forward.sql` entrega de forma segura o que quatro migrações de Novembro não conseguem entregar em produção: cancelamento de campanhas com prova de estorno, capacidade ocupada por campanhas pausadas, posição gravada nas compras com créditos, activação de campanhas de parceiros já aprovadas e pagas, e recusa de posições que o portal não apresenta.
- `20261231210000_request_role_from_current_claims.sql` corrige as funções que recusavam o próprio servidor por lerem a sessão num formato que a API já não envia. Sem ela, a configuração M-Pesa não pode ser lida.
- `20261231220000_retire_partner_portal_flag_from_functions.sql` retira de duas funções a leitura de `partner_accounts.portal_enabled`, coluna eliminada por `20261224070000`. Sem ela, nenhuma pessoa com sessão conseguiria ler oportunidades depois da actualização.
- `20261231230000_partner_cycle_functions_and_roles.sql` traz para o repositório as funções que mudam o estado de contratos, execuções e relatórios de parceiros, até aqui só existentes em produção, e substitui-as. Deixa também de exigir Super Admin em acções que os ecrãs dão a Parcerias e Comercial (execuções, campanhas, plano de acção, facturas e transferências) e corrige a renovação de contratos, que falhava sempre. Permite ainda anexar o comprovativo da transferência de uma campanha de parceiro, sem o qual nenhuma podia ser confirmada nem activada. A aprovação de contratos continua reservada ao Super Admin.
- `20270101100000_renewals_documents_and_deadline_notices.sql` faz a renovação de um serviço somar-se ao período em curso, avisa antes do fim de serviços, campanhas, verificações e certificações, emite documento para compras de créditos e campanhas pagas em dinheiro e guarda nos documentos os dados fiscais do momento.
- `20270101110000_notification_email_delivery.sql` cria a fila de avisos por email. Nada é enviado até a entrega ser activada no ecrã (ver abaixo).
- `20270101120000_second_factor_enforcement.sql` faz a API recusar uma sessão só com password quando a conta tem verificação em dois passos. Altera uma definição do papel `authenticator` (`pgrst.db_pre_request`).
- `20270101130000_configurable_price_surcharge.sql` permite somar uma taxa, definida no ecrã, aos preços pagos em dinheiro. Começa em 0%.
- A auditoria compara a cópia com o que o histórico registado deveria ter produzido e lista as diferenças (`DRIFT`); se o ensaio falhar, tenta cada migração em separado para mostrar todos os problemas de uma vez (`FAILS`). Como os registos são públicos, o que só existe em produção aparece apenas pelo nome ou por um código.
- `20261228105000_align_functions_before_rewrites.sql` repõe o texto do repositório em 19 funções antes de as migrações seguintes as alterarem por partes. Produção tem pelo menos uma com texto diferente; **rever a lista `DRIFT` da auditoria antes de aplicar**, porque uma alteração feita à mão nessas funções é substituída.
- Auditoria de 02/01/2027: as 56 migrações passam numa cópia da estrutura real. Produção tem ainda uma lista fechada de acções e gatilhos próprios no histórico operacional de parceiros; `20261231230000` aceita as acções que as funções novas gravam e evita registos em duplicado. A leitura de `contact_messages` é aberta de propósito, limitada pela política a quem tem `support.manage`.
- `check-released-copy.sh` corre todas as verificações na cópia actualizada e mostra todas as falhas de uma vez.
- `20270102100000_ecosystem_realignment.sql` retira as funções e regras do antigo portal de parceiros, sem apagar registos, e cria a visibilidade pública dos perfis profissionais, que só se aplica a quem a escolher.
- `20270102110000_cross_module_matching.sql` acrescenta competências às ofertas, a correspondência com profissionais, as sugestões e o histórico de ligações, e retira cinco funções e uma vista sem uso. A auditoria passa a indicar se as tabelas antigas sem uso têm registos.
- `20270101140000_converge_reconciled_production.sql` repõe a permissão da equipa de Parcerias para criar contactos, que se perderia se parte do pacote já tivesse sido aplicada à mão.
- As três Edge Functions de pagamento são publicadas do mesmo commit, porque a assinatura de uma RPC que elas usam muda.

Nunca usar `supabase db push` sobre a pasta completa do repositório, nem `migration repair`, nem editar `supabase_migrations.schema_migrations`.

## Efeitos a conhecer antes de autorizar

- O portal externo de parceiros é retirado: os acessos são desactivados, os convites pendentes revogados e as sessões desses utilizadores terminadas. As contas e o histórico ficam.
- São eliminadas as colunas `partner_accounts.portal_enabled` e `partner_ad_products.credit_price`. A aplicação publicada hoje pode falhar em páginas que as usem até a nova versão ser publicada.
- Pedidos de publicidade à espera de pagamento passam a ter prazo de 24 horas.
- Cada membro da equipa é encaminhado para activar a verificação em dois passos na primeira entrada na área interna. Precisa do telemóvel com uma aplicação de códigos.
- Por isso, base de dados, Edge Functions e aplicação devem ser publicadas na mesma janela, fora das horas de maior uso.

## Configuração única (proprietário)

No GitHub, em **Settings → Environments → production**:

| Tipo | Nome | Valor |
| --- | --- | --- |
| Secret | `SUPABASE_DB_PASSWORD` | palavra-passe da base de dados |
| Secret | `SUPABASE_ACCESS_TOKEN` | token de acesso Supabase, para publicar as Edge Functions |
| Secret | `VERCEL_PRODUCTION_RELEASE_TOKEN` | token Vercel |
| Variable | `PRODUCTION_DB_POOLER_HOST` | servidor do *Session pooler*, em Supabase → Connect (termina em `.pooler.supabase.com`) |
| Variable | `PRODUCTION_APPROVAL_GATE` | `enabled` |

Definir também um revisor obrigatório e permitir apenas o ramo `main`. A auditoria só precisa de `SUPABASE_DB_PASSWORD` e `PRODUCTION_DB_POOLER_HOST`.

No Vercel, em **Settings → Environment Variables → Production**, para os avisos por email:

| Nome | Valor |
| --- | --- |
| `SMTP_USER` | endereço Gmail que envia os avisos |
| `SMTP_PASSWORD` | palavra-passe de aplicação dessa conta (Conta Google → Segurança → Verificação em dois passos → Palavras-passe de aplicações); nunca a palavra-passe da conta |
| `CRON_SECRET` | texto aleatório com pelo menos 24 caracteres |

O Gmail limita o número de mensagens por dia e não permite um remetente próprio. Com um domínio confirmado, definir `RESEND_API_KEY` e `RESEND_FROM_EMAIL`, que passam a ter prioridade.

Depois da publicação, um Super Admin abre **Notificações → Entrega por email** e escolhe *Activar entrega automática*. Se `CRON_SECRET` mudar, repetir com *Actualizar ligação*. Nos avisos já em fila só seguem os recentes.

Em **Facturas e exportação**, preencher nome legal, NUIT, nota fiscal e taxa acrescida aos preços antes de vender: os documentos já emitidos não mudam.

## Sequência

1. **Auditoria.** Actions → *Production database release* → modo `audit`. Não escreve em produção. Verifica os dados existentes, compara o registo de migrações com o manifesto, copia o esquema (sem linhas) para uma base descartável e ensaia ali toda a libertação. O resumo mostra quantos acessos, sessões e pedidos serão afectados.
2. **Cópia de segurança.** Confirmar no Supabase um backup ou ponto de recuperação recente e anotar a data e hora UTC.
3. **Aplicar.** O mesmo workflow em modo `apply`, com a frase de confirmação e a referência da cópia. A auditoria repete-se; com revisor obrigatório, a escrita só começa depois da segunda aprovação.
4. **Aplicação.** Se o passo 3 terminar com sucesso, definir `PRODUCTION_DB_SCHEMA_COMPATIBILITY` e `PRODUCTION_DB_MIGRATION_RECONCILIATION` como `verified` e executar *Production release*.
5. **Verificação funcional.** Entrar como administrador, abrir o painel, a publicidade e a confiança; abrir uma empresa e o respectivo saldo; confirmar uma compra de baixo valor e abrir a respectiva factura.

## Se algo falhar

| Situação | O que fazer |
| --- | --- |
| A auditoria falha | Nada mudou. Corrigir a causa indicada e repetir. |
| Uma migração falha durante `apply` | As anteriores ficam aplicadas e registadas. Corrigir com alteração nova no repositório e repetir: o processo continua do ponto em que parou. |
| A verificação final falha depois das migrações | Não publicar a aplicação. Corrigir com uma migração nova. |
| As Edge Functions não são publicadas | Repetir `apply`: as migrações já registadas são ignoradas. Até lá, a compra de créditos fica indisponível. |
| Dados errados ou perda de dados | Suspender a utilização e restaurar o ponto de recuperação anotado. O restauro perde o que foi registado depois dele, incluindo pagamentos, que têm de ser reconciliados. |

Reverter só a aplicação para a versão anterior não chega: a base de dados nova já não tem as colunas retiradas.

## Telemóvel perdido

Um Super Admin retira a verificação em **Utilizadores → Gerir conta → Retirar dois passos**, com justificação, que fica registada. Convém haver dois Super Admins. Se o único perder o telemóvel, o proprietário do projecto Supabase elimina o factor em **Authentication → Users**, na conta dessa pessoa.

## O que o ensaio prova e o que não prova

O job `production-release-rehearsal` do CI reconstrói produção a partir da fotografia de 25/10/2026 e das migrações registadas até 24/12/2026. Sete migrações posteriores à fotografia existem apenas em produção; as quatro de que o ensaio depende têm substitutos em `scripts/release/rehearsal/missing-sources/`. A auditoria é que confirma o esquema real. O ensaio também não reproduz limites de permissões próprios da plataforma, volume de dados ou bloqueios por utilização simultânea.

## Testes em browser

`e2e/stack.sh start` cria em contentores locais uma base de dados com o esquema que a produção terá depois do pacote, mais Auth, API e Storage. `npm run build` (com as variáveis de `e2e/.env`) e `npm run test:e2e` percorrem as jornadas de visitante, empresa, comprador, vendedor e de cada cargo interno. O CI executa o mesmo no job `browser-journeys`. Nenhum destes passos contacta a produção.
