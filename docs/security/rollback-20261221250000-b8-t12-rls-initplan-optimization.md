# Rollback — B8-T12 RLS initplan optimization

**Forward migration:** `supabase/migrations/20261221250000_b8_t12_rls_initplan_optimization.sql`

**Rollback script:** `scripts/rollback/20261221250000_b8_t12_rls_initplan_optimization.sql`

The forward migration only rewrites twelve reviewed RLS policy expressions, replacing row-by-row `auth.uid()` calls with scalar subqueries. It does not change the predicate logic, role scope, command scope, table data, or grants.

## Rollback

Execute the rollback script against the same Supabase project. It recreates the same twelve policies with the original `auth.uid()` expressions. Then verify all twelve policy names and command/role scopes remain present.

No data backup or data restoration is required for this policy-only change. The rollback restores the prior performance behavior but does not alter authorization semantics.
