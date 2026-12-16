-- Remove the commerce_orders <-> commerce_order_items RLS dependency cycle.
-- The buyer-item policies need to inspect the parent order, while seller-order
-- policies inspect its items. This narrow private SECURITY DEFINER predicate
-- reads only the buyer identity and bypasses the parent table's RLS evaluation.
create or replace function private.is_commerce_order_buyer_user(p_order_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
  select exists (
    select 1
    from public.commerce_orders o
    where o.id = p_order_id
      and o.buyer_user_id = (select auth.uid())
  );
$function$;

revoke all on function private.is_commerce_order_buyer_user(uuid) from public, anon, authenticated;
grant usage on schema private to authenticated;
grant execute on function private.is_commerce_order_buyer_user(uuid) to authenticated;

drop policy if exists commerce_order_items_buyer_read on public.commerce_order_items;
create policy commerce_order_items_buyer_read
on public.commerce_order_items
for select
to authenticated
using (private.is_commerce_order_buyer_user(order_id));

drop policy if exists commerce_order_items_buyer_insert on public.commerce_order_items;
create policy commerce_order_items_buyer_insert
on public.commerce_order_items
for insert
to authenticated
with check (private.is_commerce_order_buyer_user(order_id));
