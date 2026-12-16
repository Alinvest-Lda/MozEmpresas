-- Buyer can read the parent order, its line items and its events.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
do $buyer$
begin
 if (select count(*) from public.commerce_orders) <> 1 then raise exception 'buyer cannot read own order'; end if;
 if (select count(*) from public.commerce_order_items) <> 1 then raise exception 'buyer cannot read own order items'; end if;
 if (select count(*) from public.commerce_order_events) <> 1 then raise exception 'buyer cannot read own order events'; end if;
end
$buyer$;
reset role;

-- Seller can read the order, its items and events without RLS recursion.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',false);
do $seller$
begin
 if (select count(*) from public.commerce_orders) <> 1 then raise exception 'seller cannot read associated order'; end if;
 if (select count(*) from public.commerce_order_items) <> 1 then raise exception 'seller cannot read own order item'; end if;
 if (select count(*) from public.commerce_order_events) <> 1 then raise exception 'seller cannot read associated order events'; end if;
end
$seller$;
reset role;

-- An unrelated user sees no commerce data.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',false);
do $outsider$
begin
 if (select count(*) from public.commerce_orders) <> 0 then raise exception 'outsider can read commerce orders'; end if;
 if (select count(*) from public.commerce_order_items) <> 0 then raise exception 'outsider can read commerce order items'; end if;
 if (select count(*) from public.commerce_order_events) <> 0 then raise exception 'outsider can read commerce order events'; end if;
end
$outsider$;
reset role;

do $privileges$
begin
 if not has_function_privilege('authenticated','private.is_commerce_order_buyer_user(uuid)','execute') then
  raise exception 'authenticated policy role cannot execute private buyer predicate';
 end if;
 if has_function_privilege('anon','private.is_commerce_order_buyer_user(uuid)','execute') then
  raise exception 'anon must not execute private buyer predicate';
 end if;
end
$privileges$;
