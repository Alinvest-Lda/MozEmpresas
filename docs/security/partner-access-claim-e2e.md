# Partner access claim E2E

The `partner-access-claim-e2e` workflow uses the actual database implementation, not a copied test function.

It creates a disposable PostgreSQL fixture, applies:
- `20261124214209_f375_enforce_single_active_partner_user_per_organization.sql`
- `20261124225000_f336_prevent_inactive_profile_partner_claim.sql`
- `20261221235000_partner_access_claim_execute_grants.sql`

The assertions cover account binding, authenticated identity, email matching, invitation expiry and replay, inactive profiles, disabled portals, existing memberships, single-member account rules, atomic rejection, and effective EXECUTE privileges.

The workflow runs only against its isolated PostgreSQL service. It does not connect to or modify the production Supabase project.
