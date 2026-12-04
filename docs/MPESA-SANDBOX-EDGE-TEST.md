# M-Pesa Sandbox test Edge Function

**Project:** MozEmpresas (`zikjvjzbbfzrelbkaaci`)  
**Function:** `mpesa-sandbox-test`  
**URL:** `https://zikjvjzbbfzrelbkaaci.supabase.co/functions/v1/mpesa-sandbox-test`  
**JWT verification:** enabled  
**Scope:** one fixed Sandbox C2B test only.

## Fixed test

- Customer MSISDN: `258842553641`
- Amount: `500` MZN
- Service Provider Code: `902809`
- C2B Single Stage: `https://api.sandbox.vm.co.mz:18352/ipg/v1x/c2bPayment/singleStage/`
- Query status: `https://api.sandbox.vm.co.mz:18353/ipg/v1x/queryTransactionStatus/`

The endpoint does not accept a caller-supplied MSISDN, amount, shortcode, URL, or payment body. It requires a valid Supabase user JWT and an active `platform_members` row with role `super_admin`. A unique database test key is reserved before sending the provider request, so repeated POSTs cannot issue a second payment request. An ambiguous timeout is recorded as UNKNOWN and must be reconciled with GET; do not retry POST.

## Configuration source

The earlier environment-variable setup has been superseded by the Super Admin manual configuration page. **Do not create or maintain `MPESA_API_KEY`, `MPESA_PUBLIC_KEY`, gateway URL, port, Origin, shortcode or `MPESA_SANDBOX_TEST_ENABLED` Edge Function secrets.**

- Configure the gateway and test policy in Super Admin → Configurações → M-Pesa.
- Non-secret settings are stored in the private `private.mpesa_gateway_config` table.
- API Key and Public Key are stored in Supabase Vault; the browser receives only presence flags.
- The Edge Function loads the same runtime configuration through the service_role-only `get_mpesa_gateway_runtime_config` RPC and refuses to run unless the stored environment is Sandbox and the Sandbox test toggle is enabled.
- Supabase-provided `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` remain required infrastructure credentials for the Edge Function. Keep the service-role key server-side and do not duplicate it in browser configuration.

No M-Pesa credential or gateway parameter should be copied into Vercel environment variables or this repository.

## Invocation

Use the signed-in super-admin session's access token. Do not put tokens in URLs or logs.

Start the single C2B request:

```http
POST /functions/v1/mpesa-sandbox-test
Authorization: Bearer <SUPABASE_USER_ACCESS_TOKEN>
apikey: <SUPABASE_ANON_KEY>
```

After the request is accepted, query its status:

```http
GET /functions/v1/mpesa-sandbox-test
Authorization: Bearer <SUPABASE_USER_ACCESS_TOKEN>
apikey: <SUPABASE_ANON_KEY>
```

A second POST returns HTTP 409 after a test attempt has been reserved. If the provider result is ambiguous, GET status first. The function does not settle an invoice, activate a service, or mark a payment as paid.

## Deployment state

The Edge Function is deployed and active with JWT verification. The database ledger table `public.mpesa_sandbox_test_runs` is created with RLS enabled and privileges limited to `service_role`. The provider test remains disabled until the required secrets above are saved and the enable flag is set. No M-Pesa request is sent by deployment.
