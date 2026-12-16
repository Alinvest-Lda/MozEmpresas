-- F4.11: callbacks for a superseded/failed M-Pesa attempt must be ignored
-- before loading or mutating its partner order.
do $migration$
declare
  v_definition text;
  v_old constant text := $anchor$if not found then raise exception 'PARTNER_AD_PAYMENT_NOT_FOUND'; end if;$anchor$;
  v_new constant text := $replacement$if not found then raise exception 'PARTNER_AD_PAYMENT_NOT_FOUND'; end if;
  if v_payment.status='FAILED' then
    return jsonb_build_object('ignored',true,'reason','SUPERSEDED_OR_FAILED');
  end if;$replacement$;
  v_rewritten text;
begin
  select pg_get_functiondef(
    'public.confirm_mpesa_partner_ad_payment(text,text,numeric,text)'::regprocedure
  ) into v_definition;

  if length(v_definition)-length(replace(v_definition,v_old,'')) <> length(v_old) then
    raise exception 'F411_MPESA_CONFIRM_PAYMENT_ANCHOR_COUNT_MISMATCH';
  end if;
  v_rewritten:=replace(v_definition,v_old,v_new);
  execute v_rewritten;

  select pg_get_functiondef(
    'public.fail_mpesa_partner_ad_payment(text,text,numeric,text)'::regprocedure
  ) into v_definition;

  if length(v_definition)-length(replace(v_definition,v_old,'')) <> length(v_old) then
    raise exception 'F411_MPESA_FAILURE_PAYMENT_ANCHOR_COUNT_MISMATCH';
  end if;
  v_rewritten:=replace(v_definition,v_old,v_new);
  execute v_rewritten;
end
$migration$;

revoke all on function public.confirm_mpesa_partner_ad_payment(text,text,numeric,text) from public,anon,authenticated;
grant execute on function public.confirm_mpesa_partner_ad_payment(text,text,numeric,text) to service_role;
revoke all on function public.fail_mpesa_partner_ad_payment(text,text,numeric,text) from public,anon,authenticated;
grant execute on function public.fail_mpesa_partner_ad_payment(text,text,numeric,text) to service_role;
