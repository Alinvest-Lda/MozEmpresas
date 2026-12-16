-- F4.00: M-Pesa callbacks must respect the same contracted activation window as credit settlement.
-- Use whitespace-tolerant matching because pg_get_functiondef formats PL/pgSQL
-- statements according to the function's original source layout.
do $migration$
declare
  v_definition text;
  v_pattern constant text :=
    'update public[.]partner_ad_campaigns[[:space:]]+set status=''ACTIVE'',updated_at=now[(][)][[:space:]]+where id=v_order[.]campaign_id and status=''APPROVED'';';
  v_replacement constant text :=
    'update public.partner_ad_campaigns set status=case ' ||
    'when starts_at is not null and starts_at<=now() and ends_at is not null and ends_at>now() ' ||
    'then ''ACTIVE'' else ''APPROVED'' end,updated_at=now() ' ||
    'where id=v_order.campaign_id and status=''APPROVED'';';
  v_rewritten text;
begin
  select pg_get_functiondef(
    'public.confirm_mpesa_partner_ad_payment(text,text,numeric,text)'::regprocedure
  ) into v_definition;

  if regexp_count(v_definition,v_pattern) <> 1 then
    raise exception 'F400_MPESA_ACTIVATION_ANCHOR_COUNT_MISMATCH';
  end if;

  v_rewritten:=regexp_replace(v_definition,v_pattern,v_replacement,'g');
  if v_rewritten=v_definition or position('starts_at<=now()' in v_rewritten)=0 then
    raise exception 'F400_REWRITE_INCOMPLETE';
  end if;

  execute v_rewritten;
end
$migration$;

revoke all on function public.confirm_mpesa_partner_ad_payment(text,text,numeric,text) from public,anon,authenticated;
grant execute on function public.confirm_mpesa_partner_ad_payment(text,text,numeric,text) to service_role;
