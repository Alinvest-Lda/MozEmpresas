do $verify$
declare
  v_definition text := pg_get_functiondef('public.admin_cancel_platform_service_order(uuid,text,text)'::regprocedure);
  v_config text[];
begin
  if not exists (
    select 1 from pg_proc p
    where p.oid='public.admin_cancel_platform_service_order(uuid,text,text)'::regprocedure
      and p.prosecdef
      and p.proconfig @> array['search_path=public, pg_temp']
  ) then
    raise exception 'Service-order cancellation RPC is not SECURITY DEFINER with pinned search_path';
  end if;
  if position('auth.uid()' in v_definition)=0
     or position('pm.role = ''super_admin''' in v_definition)=0
     or position('pm.active = true' in v_definition)=0 then
    raise exception 'Super Admin actor guard missing';
  end if;
  if position('for update' in lower(v_definition))=0
     or position('ORDER_ALREADY_ADJUSTED' in v_definition)=0 then
    raise exception 'Order locking or duplicate-adjustment guard missing';
  end if;
  if position('v_payment.business_id is distinct from v_order.business_id' in v_definition)=0
     or position('v_payment.amount_mzn is distinct from v_order.amount_mzn' in v_definition)=0
     or position('v_payment.currency is distinct from v_order.currency' in v_definition)=0
     or position('v_payment.method is distinct from v_order.payment_method' in v_definition)=0 then
    raise exception 'Exact payment-to-order reconciliation guards missing';
  end if;
  if position('REFUND_REFERENCE_CONFLICTS_WITH_PAYMENT' in v_definition)=0
     or position('REFUND_REFERENCE_ALREADY_USED' in v_definition)=0
     or position('EXTERNAL_REFUND_REFERENCE_NOT_APPLICABLE' in v_definition)=0 then
    raise exception 'Refund reference collision/reuse guards missing';
  end if;
  if position('CREDIT_REFUND' in v_definition)=0
     or position('MPESA_REFUND' in v_definition)=0
     or position('financial_documents' in v_definition)=0 then
    raise exception 'Credit refund, provider refund or document void flow missing';
  end if;
  if has_function_privilege('anon','public.admin_cancel_platform_service_order(uuid,text,text)','EXECUTE') then
    raise exception 'anon unexpectedly has EXECUTE on service-order cancellation';
  end if;
  if not has_function_privilege('authenticated','public.admin_cancel_platform_service_order(uuid,text,text)','EXECUTE') then
    raise exception 'authenticated lost EXECUTE required by the guarded RPC';
  end if;
end
$verify$;
