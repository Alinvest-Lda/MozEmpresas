# M-Pesa Open API — Sandbox integration readiness

**Historical snapshot:** 24 November 2026  
**Repository:** `Alinvest-Lda/MozEmpresas`  

> **Current configuration model:** the environment-variable instructions in this historical readiness note were superseded by the Super Admin manual configuration and Supabase Vault flow. Do not follow any old `MPESA_*` hosting-secret instructions below. See `docs/MPESA-MANUAL-CONFIGURATION-AND-GAP-REVIEW.md` and `docs/MPESA-SANDBOX-EDGE-TEST.md` for the active model.

## Sandbox configuration

The active runtime configuration is managed from **Super Admin → Configurações → M-Pesa**. Non-secret gateway settings are stored in the private `private.mpesa_gateway_config` table; API Key and Public Key are stored in Supabase Vault. The checkout and the `mpesa-sandbox-test` Edge Function load the same configuration through the service_role-only `get_mpesa_gateway_runtime_config` RPC.

Do not configure M-Pesa gateway values as hosting environment variables. The `.env.example` no longer lists the obsolete `MPESA_API_KEY`, `MPESA_PUBLIC_KEY`, URL, port, Origin or shortcode variables. Supabase infrastructure credentials used by the Edge Function remain managed by Supabase and are not gateway configuration.

The Super Admin form validates the Sandbox host against `api.sandbox.vm.co.mz`, stores the merchant Service Provider Code and routing paths, and exposes only credential-presence flags to the browser. Production requires an explicit environment selection and HTTPS, but must remain unused until the account's Production host/ports and provider approval are independently confirmed.

Sandbox routing defaults documented in the supplied API material:
- C2B Single Stage: `POST`, port `18352`, path `/ipg/v1x/c2bPayment/singleStage/`.
- Query Transaction Status: `GET`, port `18353`, path `/ipg/v1x/queryTransactionStatus/`.
- Origin: `developer.mpesa.vm.co.mz`.
- No `MPESA_WEBHOOK_SECRET` is assumed or fabricated.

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

1. Confirm that the Super Admin M-Pesa page shows the Sandbox environment, expected host/ports/paths, Service Provider Code, and both credentials as configured (without displaying their values).
2. Confirm that the Sandbox test toggle is enabled only for the approved one-time test and that the configured MSISDN/amount match the approved test.
3. Submit one controlled Sandbox request and record its Conversation ID / ThirdPartyReference from the result ledger.
4. Use the authenticated status query to reconcile the request. A timeout is an unknown outcome; query status before any further action and do not blindly repeat the C2B POST.
5. Do not treat an accepted C2B request or `Completed` status alone as final settlement unless the documented provider response supplies the transaction identifier and settlement mapping required by the relevant financial RPC.
6. Keep callback-driven settlement disabled until Vodacom confirms callback authenticity and the account's synchronous/asynchronous mode.

## Scope of this intervention

Changes were made on GitHub `main` and in the connected Supabase database only. No Vercel configuration, deployment, or live Production call was performed. No real or Sandbox charge has yet been executed from this session.## Scope of this historical note

This document records earlier implementation decisions and must not be used as a live deployment checklist. The active gateway configuration is maintained in the Super Admin interface and Supabase Vault. No claim of a successful live Sandbox charge or Production transaction is made by this document.
