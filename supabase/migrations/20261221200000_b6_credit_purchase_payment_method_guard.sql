-- B6.11: an M-Pesa settlement RPC must not settle a bank-transfer request.
-- The request row is locked by the existing function before this guard executes.
do $migration$
declare
  v_definition text;
  v_old constant text := $anchor$if not found then raise exception 'PAYMENT_REFERENCE_NOT_FOUND'; end if;$anchor$;
  v_new constant text := $replacement$if not found then raise exception 'PAYMENT_REFERENCE_NOT_FOUND'; end if;
  if v_request.payment_method is distinct from 'MPESA' then
    raise exception 'CREDIT_PURCHASE_PAYMENT_METHOD_MISMATCH';
  end if;$replacement$;
  v_rewritten text;
begin
  select pg_get_functiondef(
    'public.confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb)'::regprocedure
  ) into v_definition;

  if length(v_definition)-length(replace(v_definition,v_old,'')) <> length(v_old) then
    raise exception 'B6.11_CREDIT_PURCHASE_PAYMENT_METHOD_ANCHOR_MISMATCH';
  end if;

  v_rewritten := replace(v_definition,v_old,v_new);
  execute v_rewritten;
end
$migration$;

revoke all on function public.confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb)
  from public, anon, authenticated;
grant execute on function public.confirm_mpesa_credit_purchase(text,text,numeric,text,jsonb)
  to service_role;
