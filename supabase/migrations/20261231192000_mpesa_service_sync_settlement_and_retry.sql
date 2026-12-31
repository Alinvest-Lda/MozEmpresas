-- Complete the existing platform-service M-Pesa checkout using the ALINVEST guide.
alter table public.financial_payments
  add column if not exists mpesa_transaction_reference text;

create unique index if not exists financial_payments_mpesa_transaction_reference_uidx
  on public.financial_payments (mpesa_transaction_reference)
  where mpesa_transaction_reference is not null;

-- Fail a service payment only for an explicit, documented terminal provider response.
create or replace function public.fail_mpesa_platform_service_payment(
  p_payment_reference text,
  p_response_code text,
  p_response_desc text,
  p_failed_at timestamptz default now()
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_payment public.financial_payments%rowtype;
  v_order public.platform_service_orders%rowtype;
begin
  if coalesce(auth.role(),'') <> 'service_role' then
    raise exception 'SERVICE_ROLE_REQUIRED';
  end if;
  if p_payment_reference is null or p_payment_reference !~ '^SERVICE:[0-9a-fA-F-]{36}$'
     or p_response_code is null or p_response_code !~ '^INS-[0-9]+$'
     or p_response_desc is null or length(p_response_desc)>500
     or p_failed_at is null then
    raise exception 'INVALID_MPESA_SERVICE_FAILURE';
  end if;
  if p_response_code not in (
    'INS-1','INS-2','INS-4','INS-5','INS-6','INS-13','INS-14','INS-15',
    'INS-16','INS-17','INS-18','INS-19','INS-20','INS-21','INS-22',
    'INS-2006','INS-2051','INS-995','INS-996','INS-23'
  ) then
    raise exception 'MPESA_FAILURE_CODE_NOT_TERMINAL';
  end if;

  select * into v_payment from public.financial_payments
  where reference=p_payment_reference and method='MPESA'
  for update;
  if not found then raise exception 'SERVICE_PAYMENT_NOT_FOUND'; end if;
  select * into v_order from public.platform_service_orders
  where id=split_part(p_payment_reference,':',2)::uuid
  for update;
  if not found or v_order.business_id is distinct from v_payment.business_id then
    raise exception 'SERVICE_ORDER_NOT_FOUND';
  end if;

  if v_payment.status='CONFIRMED' or v_order.status in ('PAID','PROCESSING','COMPLETED') then
    return jsonb_build_object('ignored',true,'reason','ALREADY_SETTLED','order_id',v_order.id);
  end if;
  if v_payment.status<>'PENDING' or v_order.status<>'PENDING_PAYMENT' then
    return jsonb_build_object('ignored',true,'reason','NOT_PENDING','order_id',v_order.id);
  end if;

  update public.financial_payments
  set status='FAILED',mpesa_response_code=p_response_code,
      mpesa_response_desc=left(p_response_desc,500)
  where id=v_payment.id;
  update public.platform_service_orders
  set status='FAILED',renewal_status='NONE',updated_at=p_failed_at
  where id=v_order.id;

  return jsonb_build_object('failed',true,'order_id',v_order.id,'payment_id',v_payment.id);
end
$function$;

revoke all on function public.fail_mpesa_platform_service_payment(text,text,text,timestamptz)
  from public,anon,authenticated;
grant execute on function public.fail_mpesa_platform_service_payment(text,text,text,timestamptz)
  to service_role;
