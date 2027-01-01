# M-Pesa Open API — Sandbox integration readiness

**Checked:** 24 November 2026  
**Repository:** `Alinvest-Lda/MozEmpresas`, branch `main`

## Sandbox configuration

The implementation is deliberately locked to Vodacom Sandbox. The server refuses to load M-Pesa configuration unless both conditions are true:

- `MPESA_ENVIRONMENT=sandbox`
- `MPESA_API_BASE_URL=https://api.sandbox.vm.co.mz`

Sandbox routing values reflected in the supplied HTTP/API examples:

- C2B Single Stage: `POST`, port `18352`, path `/ipg/v1x/c2bPayment/singleStage/`.
- Query Transaction Status: `GET`, port `18353`, path `/ipg/v1x/queryTransactionStatus/`.
- Origin: `developer.mpesa.vm.co.mz`.
- Service Provider Code: `902809` (the Organization Shortcode supplied for this merchant account).
- API Key and Public Key remain server-side secrets and must never be prefixed with `NEXT_PUBLIC_`.
- `MPESA_SERVICE_PROVIDER_CODE` is the Open API routing identifier; it is not duplicated with a callback-only merchant field.
- No `MPESA_WEBHOOK_SECRET` is assumed or fabricated.

The Sandbox host/ports and request contract are based on the user's supplied Vodacom portal material and HTTP example. A successful mocked test validates our request construction, not the provider's acceptance of a live Sandbox request.

## Implemented in the repository

- `lib/payments/mpesa-client.ts`: server-only RSA Bearer token generation (32-character API Key, X.509 DER/SPKI RSA-4096 public key, PKCS#1 v1.5, Base64 ciphertext), HTTPS-only requests, JSON headers, Origin header, 15-second timeout and no request/credential logging.
- The client exposes C2B Single Stage and Query Transaction Status using the documented request fields.
- Sandbox-only environment guard prevents accidentally routing this checkout to the Production host.
- Account settings include a private M-Pesa payer number field. Numbers are stored in `public.user_payment_settings`, not in the public-readable `profiles` relation.
- `user_payment_settings` has RLS enabled, authenticated-user-only grants, and policies restricting SELECT/INSERT/UPDATE to the row whose `user_id` equals `auth.uid()`. Anonymous access is denied.
- The checkout pre-fills the saved number, permits a checkout-time change, validates the Mozambique international format (`258XXXXXXXXX`), and sends it as `input_CustomerMSISDN`.
- Checkout creates the existing idempotent pending service order, stores the payer MSISDN and unique third-party reference in `financial_payments`, and then calls the Sandbox C2B endpoint with the five documented string fields.
- Provider conversation ID, response code and description are stored for later reconciliation. A network timeout is treated as an unknown outcome; the code does not blindly retry and risk issuing a duplicate request.
- The finance page now provides an authenticated, user-initiated status check for pending platform-service M-Pesa payments. It queries using the stored ThirdPartyReference and ConversationID (or ThirdPartyReference fallback), verifies the returned ThirdPartyReference exactly, and records the status response, response code, description, check timestamp and check count.
- Status reconciliation treats `Cancelled` and `Expired` as terminal only when Vodacom returns `INS-0`; the pending payment becomes `FAILED`, and the service order becomes `CANCELLED` or `FAILED`. `N/A` remains pending. `Completed` is recorded and shown to the user but does not settle the payment.
- Database migrations add the payment correlation fields and private payer settings. They have been applied to the connected Supabase project and verified by read-only schema/privilege queries.
- Automated client tests cover RSA token encryption, C2B payload/headers, status query parameters, and rejection of Production environment configuration.

## Important payment-state boundary

An accepted C2B request or an initial `INS-0` response is not treated as proof that the customer completed payment. The current checkout deliberately leaves the order/payment pending. It does not activate a subscription, mark the invoice paid, or credit a wallet merely because the API request returned.

The Query Transaction Status endpoint is now wired into a manual reconciliation action in Gestão financeira. A complete automatic settlement flow still requires the definitive provider transaction identifier and response mapping to the existing settlement RPCs. The supplied status response documents `output_ResponseTransactionStatus`, `output_ConversationID`, `output_ThirdPartyReference`, `output_ResponseCode` and `output_ResponseDesc`; it does not establish a separate provider transaction ID field in that response. Therefore a `Completed` status is not enough to mark the payment paid or activate the service.

## Callback / webhook boundary

The obsolete custom HMAC callback endpoint was removed from the repository. It expected a custom payload and HMAC headers not confirmed by the supplied Vodacom documentation, so it must not be registered as a Vodacom Response URL. The callback helper and its isolated tests were removed with that endpoint.

No callback listener is currently enabled. Until the provider confirms callback authentication and the account's synchronous/asynchronous mode, settlement remains dependent on documented status reconciliation and the appropriate existing settlement RPC; do not enable automated callback settlement.

## What remains before a real Sandbox payment test

1. Ensure the runtime that executes the server action has the Sandbox values for `MPESA_ENVIRONMENT`, `MPESA_API_KEY`, `MPESA_PUBLIC_KEY`, `MPESA_API_BASE_URL`, `MPESA_ORIGIN`, `MPESA_C2B_PORT`, `MPESA_STATUS_PORT`, and `MPESA_SERVICE_PROVIDER_CODE`.
2. Confirm the target test MSISDN is enabled/eligible in Vodacom Sandbox and has test balance/credentials as required by the provider.
3. Run the app from an environment with those Sandbox secrets; submit one M-Pesa checkout and record the returned Conversation ID / ThirdPartyReference.
4. Open Gestão financeira and use **Consultar estado** on the pending M-Pesa payment. Verify the ThirdPartyReference returned by Vodacom matches the stored reference.
5. For `Completed`, obtain the final provider transaction ID through a documented provider response or authenticated callback and then reconcile it with the existing settlement RPC. For `Cancelled` or `Expired`, the verified status check marks the pending payment/order as terminal. `N/A` remains pending.
6. Confirm the provider's callback authenticity mechanism and synchronous/asynchronous account mode before registering a Response URL or enabling callback-driven settlement.

## Scope of this intervention

Changes were made on GitHub `main` and in the connected Supabase database only. No Vercel configuration, deployment, or live Production call was performed. No real or Sandbox charge has yet been executed from this session.


## B8 update — callback receipt and settlement boundary (16 December 2026)

- Deployed Supabase Edge Function `mpesa-c2b-callback` with JWT verification disabled only because it is the provider's inbound callback endpoint. It validates body size and required fields, correlates the ThirdPartyReference to a pending M-Pesa payment, and records the callback through a service-role-only RPC.
- The supplied portal guide does not define callback request authentication/signatures. Therefore callback receipt is **not** trusted as proof of payment and cannot settle any financial record by itself.
- The callback response echoes `output_OriginalConversationID`, `output_ResponseCode=0`, `output_ResponseDesc`, and `output_ThirdPartyConversationID` as documented.
- Duplicate deliveries are idempotently counted by provider TransactionID. Conflicting reuse of a TransactionID is rejected.
- Payment reconciliation now uses the callback TransactionID as a Query Transaction Status candidate, verifies ThirdPartyReference and ConversationID against the authenticated provider response, and invokes the existing service-order settlement RPC only when status is `Completed`, response code is `INS-0`, and a provider TransactionID is available.
- C2B immediate `output_TransactionID` is now persisted where returned.
- Callback events are marked reconciled only after the settlement RPC succeeds.
- The callback endpoint does not accept user credentials, raw payment amounts, or client-selected settlement destinations.

## Current live configuration state

The connected Supabase project currently has **no** row in `private.mpesa_gateway_config`, no M-Pesa API Key/Public Key entries in Vault under the MozEmpresas secret names, and no Sandbox test run. The Edge Function `mpesa-sandbox-test` is active; `mpesa-c2b-callback` is also active.

The existing Vercel `MPESA_*` variables are scoped to **Production**. They are not copied into the Sandbox Vault because the provider guide explicitly requires separate credentials for Sandbox and Production. The API Key and Public Key in the archived pasted portal documentation are sample credentials from developer material, not verified account-specific Sandbox credentials; they must not be configured as ALINVEST credentials.

Remaining external prerequisites:
1. Enter the actual Sandbox API Key (32 characters) and matching RSA-4096 X.509 Public Key into the Super Admin M-Pesa configuration page. The page writes them to Supabase Vault and never returns them to the browser.
2. Confirm the account-specific Sandbox Service Provider Code and an enabled Sandbox MSISDN. Do not treat example values `171717` or `258843330333` as merchant-owned credentials.
3. Register the deployed callback URL in the Vodacom Developer Portal only after the provider confirms the callback sender/authentication model and account mode.
4. Run the one-time Sandbox test and verify callback plus Query Transaction Status; test cancelled, expired, insufficient-balance, duplicate-reference and timeout outcomes.

No Production credentials were changed, no real payment was sent, and no Vercel deployment was made.


### Callback transport constraint
The supplied portal reference states that asynchronous callback URLs must use HTTPS and restricts callback destination ports to 11000–19000. The deployed Supabase Edge Function uses the standard HTTPS endpoint on port 443, outside that range. It is therefore an implementation/test endpoint only and must not yet be registered as the Response URL. Vodafone must confirm whether this restriction applies to this account/API and approve a reachable HTTPS listener on an allowed port. Until then, keep synchronous mode and use authenticated Query Transaction Status reconciliation only.


## Super Admin configuration UX update — 16 December 2026

- The Super Admin sidebar now links directly to **Sistema → API M-Pesa** at `/dashboard/admin/configuracoes/mpesa`.
- The configuration page defaults to Sandbox, confirmed ALINVEST Service Provider Code `902809`, ports 18352/18353, the documented C2B and Query Status paths, and a controlled test amount of 500 MZN.
- Sandbox test MSISDN is intentionally optional and left blank. Test execution remains disabled until the operator later enters an authorised test contact and explicitly enables testing.
- The Vault credential rotation function now uses the consistent secret name `mozempresas_mpesa_public_key`; the previous typo `mozempesas_mpesa_public_key` was corrected before any credential was stored.
- No Sandbox or Production credentials have been entered. Production secrets were not read or copied. No test contact is registered.
- The save path remains Super Admin-only, validates API Key length (32), RSA X.509 public key shape, environment host, ports, paths, shortcode, and requires an audit reason. Secret values are never returned to the browser.


## B6.12 — C2B para aquisição de créditos (21 de Dezembro de 2026)

A compra de créditos passou a ter um fluxo C2B próprio no repositório:

1. O utilizador escolhe o pacote, a empresa e introduz o MSISDN.
2. O servidor cria o pedido com referência única e o Edge Function `mpesa-credit-purchase` valida JWT, utilizador, poderes sobre a empresa e configuração Sandbox.
3. Uma RPC bloqueia o pedido e reserva a tentativa antes de qualquer chamada ao gateway, impedindo submissões concorrentes/duplicadas.
4. O C2B Single Stage envia o montante exacto do pedido, o MSISDN, a referência e o shortcode configurado.
5. O callback apenas regista uma notificação não autenticada, após correspondência exacta de referência e ConversationID; nunca credita a carteira.
6. A consulta autenticada Query Transaction Status confirma a referência. Apenas `INS-0`, `Completed` e um TransactionID validado encaminham para a RPC transaccional de creditação, que actualiza pedido, carteira, evento e ledger na mesma transacção.
7. Um resultado de rede incerto não provoca reenvio automático. O utilizador consulta o estado antes de qualquer outra acção.

A resposta do Query Transaction Status pode não incluir `output_TransactionID`. Nesse caso, o sistema só pode usar o TransactionID recebido no callback como referência de consulta depois de a própria consulta autenticada do operador confirmar o estado e a ThirdPartyReference exacta. Se não houver identificador verificável, não há creditação.

Desde 01/01/2027 a compra de créditos segue o ambiente configurado, como a de serviços; em Sandbox só o número de teste autorizado pode pagar. A implementação não foi publicada no Supabase nem testada com uma cobrança real/Sandbox nesta intervenção. As migrations B6.7–B6.12 continuam pendentes de release controlado. A função de callback actual usa endpoint HTTPS standard na porta 443; a restrição documental de portas 11000–19000 continua por esclarecer com a Vodafone e impede registar a URL como Response URL até confirmação do operador.

O código não presume que o shortcode, as credenciais ou o callback estejam operacionais só por existirem campos de configuração. Antes de produção, é obrigatória a validação do Sandbox, confirmação formal da porta/assinatura do callback, revisão do ambiente Production e execução de E2E com dados de teste autorizados.


### Limite de evidência sobre o montante cobrado
O contrato de Query Transaction Status disponível no material de integração não apresenta um campo de montante liquidado na resposta. O fluxo envia ao C2B o montante exacto do pedido guardado na base de dados e valida a ThirdPartyReference, o estado, o código de resposta e o identificador da transacção; contudo, não consegue comparar independentemente o montante efectivamente debitado com o montante solicitado através desta resposta. Antes de produção, a Vodafone deve confirmar um meio oficial de consultar/receber o montante e o identificador do comerciante no resultado final. Até essa confirmação, a prova de montante assenta no valor enviado pelo sistema na iniciação, não numa reconciliação independente do valor liquidado.


### Robustez do callback e âmbito da auditoria (21 de Dezembro de 2026)

O callback de compras de créditos conserva notificações elegíveis mesmo que cheguem antes de a resposta C2B persistir o ConversationID. A associação posterior continua condicionada à igualdade exacta do ConversationID e a consulta autenticada Query Transaction Status; a notificação nunca liquida por si só. A listagem de auditoria do Super Admin filtra os eventos pelas referências existentes em pedidos de compra de créditos, para não misturar notificações de outros fluxos M-Pesa.


## Implementação alinhada com o guia ALINVEST — 31 Dezembro 2026

Esta secção prevalece sobre as decisões anteriores deste documento que indiquem Origin `developer.mpesa.vm.co.mz`, Sandbox HTTP, timeout de 15 segundos, MSISDN genérico 82–89 ou liquidação exclusivamente por consulta.

- Hosts: `https://api.sandbox.vm.co.mz` e `https://api.vm.co.mz`; HTTPS é obrigatório nos dois ambientes.
- Service Provider Code de Sandbox: `171717`; em Produção deve ser introduzido o código próprio atribuído à conta.
- C2B Single Stage: POST na porta 18352, caminho `/ipg/v1x/c2bPayment/singleStage/`.
- Query Transaction Status: GET na porta 18353, caminho `/ipg/v1x/queryTransactionStatus/`.
- Cabeçalho Origin fixo: `*`.
- Autorização: API Key de 32 caracteres cifrada com RSA PKCS#1 v1.5 usando a Public Key RSA X.509; Bearer recebe o ciphertext em Base64. A implementação aceita a chave em PEM ou Base64 DER/SPKI.
- Referências C2B: alfanuméricas, 1–20 caracteres. MSISDN: apenas Vodacom 84/85 no formato `258XXXXXXXXX`.
- Timeout configurado por omissão: 60 segundos (máximo 60 segundos).
- A resposta C2B `INS-0` só conclui a compra quando também contém `output_TransactionID` válido. Nesse caso, a RPC transaccional grava o evento, credita a carteira e marca o pedido como pago na mesma transacção.
- `INS-9`, `INS-10` e respostas sem código permanecem pendentes. A consulta usa `output_TransactionID` como `input_QueryReference`; não usa ConversationID nem a ThirdPartyReference como substituto. Se ainda não existir TransactionID, o utilizador pode repetir o pedido com a mesma referência, nunca criar uma nova cobrança.
- `INS-16` é repetido no máximo três vezes com a mesma TransactionReference; esgotadas as tentativas, o pedido é marcado como recusado.
- O callback permanece apenas como registo/auditoria e nunca liquida uma compra por si só.
- O teste Sandbox também persiste o TransactionID e consulta o estado usando esse identificador.

As alterações estão preparadas numa branch e numa migration versionada. A migration não foi aplicada à base de dados ligada, as credenciais não foram introduzidas, nenhum pedido C2B foi enviado e não houve deploy nem publicação. A aceitação real depende de executar os testes automatizados e, depois de configurar credenciais Sandbox válidas e um MSISDN de teste autorizado, realizar uma cobrança de teste controlada.

## Verificação da configuração — 31 de Dezembro de 2026

Esta secção prevalece sobre as anteriores.

- **Onde se configura:** apenas em Administração → API M-Pesa. As variáveis `MPESA_*` do alojamento não são lidas por nenhum código e podem ser retiradas.
- **Migração 20261231190000:** falhava se já existisse uma configuração guardada, porque o registo de alterações exige justificação. Agora regista-a.
- **Leitura da configuração pelo servidor:** as funções internas liam o papel da sessão num formato retirado da API e recusavam o próprio servidor. A migração 20261231210000 corrige-o; confirmado com a API real em ambiente local.
- **Regras de gravação:** os endereços passam a ser só `https://api.sandbox.vm.co.mz` e `https://api.vm.co.mz`; o número de teste só pode ser 84/85; mudar de ambiente exige a API Key e a Public Key desse ambiente.
- **Public Key em PEM:** era guardada de uma forma que a cifra não conseguia ler. É agora normalizada ao guardar, e as já guardadas são lidas correctamente.
- **Sandbox no site público:** o Sandbox não movimenta dinheiro. Por isso, enquanto estiver configurado, só o número de teste autorizado pode pagar serviços ou créditos, e só com os testes activados. Sem configuração, a opção M-Pesa não é apresentada.
- **Resposta `INS-16` e códigos não documentados:** `INS-16`, esgotadas as três tentativas, fecha o pedido como recusado; um código desconhecido fica pendente e pode ser repetido com a mesma referência. Antes, ambos deixavam o pedido preso.
- **Compra de créditos em Produção:** aberta no código desde 01/01/2027, no mesmo ambiente da compra de serviços. Só funciona com credenciais de produção guardadas no ecrã de administração e ainda não foi ensaiada com uma cobrança real.

Por confirmar: não foi feita nenhuma cobrança, nem de teste. Faltam as credenciais Sandbox da ALINVEST, o número de teste autorizado e, para Produção, o Service Provider Code próprio.
