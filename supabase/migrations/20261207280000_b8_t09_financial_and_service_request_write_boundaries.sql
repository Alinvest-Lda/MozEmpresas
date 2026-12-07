-- Financial balances/transactions, platform staff membership and platform
-- service orders are written through validated SECURITY DEFINER RPCs. Their
-- client roles need scoped reads only. Service-request updates likewise use
-- the reasoned quote/assignment/admin RPCs rather than direct PostgREST writes.
revoke insert, update, delete, truncate, trigger, references
  on table
    public.business_credit_wallets,
    public.credit_transactions,
    public.platform_members,
    public.platform_service_orders
  from public, anon, authenticated;

grant select on table
  public.business_credit_wallets,
  public.credit_transactions,
  public.platform_members,
  public.platform_service_orders
  to authenticated;

-- Subscription records are derived from verified payments and are changed
-- through checkout/payment/admin RPCs, not direct client table updates.
drop policy if exists "service subscriptions owner update" on public.platform_service_subscriptions;
revoke insert, update, delete, truncate, trigger, references
  on table public.platform_service_subscriptions, public.business_plan_subscriptions
  from public, anon, authenticated;
grant select on table public.platform_service_subscriptions, public.business_plan_subscriptions
  to authenticated;

drop policy if exists "service requests requester update" on public.service_requests;
revoke update, delete, truncate, trigger, references
  on table public.service_requests
  from public, anon, authenticated;
grant select, insert on table public.service_requests to authenticated;
