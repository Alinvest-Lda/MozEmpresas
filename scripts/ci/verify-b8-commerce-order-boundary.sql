\set ON_ERROR_STOP on
-- Direct INSERT must fail, even when the caller supplies their own buyer id.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);
do $$
begin
  begin
    insert into public.commerce_orders(buyer_user_id,status,currency,subtotal,total)
    values ('00000000-0000-4000-8000-000000000001','INTERESTED','MZN',1,1);
    raise exception 'ASSERTION_FAILED: direct order insert was accepted';
  exception when insufficient_privilege then null;
  end;
end $$;

-- The validated creation RPC sets the transaction-local boundary marker.
select public.create_commerce_order(
 '10000000-0000-4000-8000-000000000001', null, 2, 'Pedido de teste'
) as created_order_id \gset
reset role;

-- The buyer cannot alter financial fields directly.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);
do $$
begin
  begin
    update public.commerce_orders set total=1;
    raise exception 'ASSERTION_FAILED: direct financial update was accepted';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Seller RPCs retain their validated state and progress transitions.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',false);
select public.transition_commerce_order(:'created_order_id','CONTACTED','seller contact');
select public.transition_commerce_order(:'created_order_id','NEGOTIATING','negotiation');
select public.transition_commerce_order(:'created_order_id','AGREED','agreement');
select public.update_commerce_order_progress(:'created_order_id','PAID','IN_PROGRESS','TEST-REF');
do $$
declare v_order public.commerce_orders%rowtype;
begin
  select * into v_order from public.commerce_orders limit 1;
  if v_order.status <> 'AGREED' or v_order.payment_status <> 'PAID'
     or v_order.total <> 200 or v_order.payment_reference <> 'TEST-REF' then
    raise exception 'ASSERTION_FAILED: validated RPC mutation did not persist expected values';
  end if;
end $$;
reset role;

-- A forged marker is not available to ordinary PostgREST table writes; the
-- test deliberately confirms a caller without the RPC cannot mutate status.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',false);
do $$
begin
  begin
    update public.commerce_orders set status='COMPLETED';
    raise exception 'ASSERTION_FAILED: direct status transition was accepted';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
