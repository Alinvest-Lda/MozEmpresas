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

drop policy if exists "service requests requester update" on public.service_requests;
revoke update, delete, truncate, trigger, references
  on table public.service_requests
  from public, anon, authenticated;
grant select, insert on table public.service_requests to authenticated;
