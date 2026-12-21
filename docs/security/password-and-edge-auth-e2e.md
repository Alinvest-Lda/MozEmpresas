# Authenticated Edge HTTP and compromised-password controls

## Authenticated production HTTP smoke

The production release workflow signs in to Supabase Auth using a dedicated, active test account whose `platform_members` row has `role = 'super_admin'` and `active = true`. It then sends the resulting real access token to the deployed `mpesa-sandbox-test` Edge Function using GET only. The test never starts an M-Pesa payment.

Configure these as **environment-scoped GitHub Actions secrets** on the protected production environment:

- `SUPABASE_E2E_ANON_KEY`: the project's publishable/anon key.
- `SUPABASE_E2E_SUPER_ADMIN_EMAIL`: email of the dedicated E2E super-admin account.
- `SUPABASE_E2E_SUPER_ADMIN_PASSWORD`: password of that account.

Do not put these values in repository files, variables, workflow logs, or chat. The workflow fails closed if a secret is absent, sign-in fails, or the Edge Function rejects the valid session. A successful HTTP 200 or the expected 404 (no sandbox test record) proves that the request passed both Supabase Auth and the active super-admin role check.

The test account should be dedicated to release verification, have no personal data, and be excluded from normal business operations. Rotate its password if it is ever exposed.

## Compromised-password protection on Free plan

Supabase's native leaked-password protection is a Pro-and-above feature. MozEmpresas therefore enforces equivalent application-level checks using the Have I Been Pwned Pwned Passwords range API with k-anonymity:

- SHA-1 is calculated locally; only the first five hexadecimal characters are sent.
- The full password and complete hash are never sent to HIBP.
- A password found in the exposed corpus is rejected.
- If the provider is unavailable, the operation fails closed rather than storing an unchecked password.

The same check is applied before account creation, password recovery, and authenticated account password changes. Password complexity remains enforced independently. Tests cover exposed, safe, malformed, unavailable, and network-failure responses, as well as the account-change action.
