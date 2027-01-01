-- Forward compatibility for the six-argument RPC called by the released Edge Function.
-- Preserve the legacy five-argument overload; the Edge Function needs the provider
-- TransactionID so that later status queries can reconcile uncertain outcomes.
create or replace function public.finish_mpesa_credit_purchase_initiation(
  p_request_id uuid,
  p_attempt_state text,
  p_conversation_id text,
  p_provider_transaction_id text,
  p_response_code text,
  p_response_desc text
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_request public.credit_purchase_requests%rowtype;
  v_result jsonb;
  v_tx text := nullif(trim(coalesce(p_provider_transaction_id,'')),'');
begin
  if coalesce(auth.role(),'') <> 'service_role' then
    raise exception 'SERVICE_ROLE_REQUIRED' using errcode='42501';
  end if;
  if p_request_id is null or p_attempt_state not in ('ACCEPTED','REJECTED','UNKNOWN')
     or length(coalesce(p_conversation_id,''))>160
     or length(coalesce(p_response_code,''))>80
     or length(coalesce(p_response_desc,''))>500
     or length(coalesce(v_tx,''))>160 then
    raise exception 'INVALID_MPESA_INITIATION_RESULT' using errcode='22023';
  end if;

  select * into v_request
  from public.credit_purchase_requests
  where id=p_request_id
  for update;
  if not found then raise exception 'CREDIT_PURCHASE_NOT_FOUND'; end if;

  if v_request.mpesa_attempt_state in ('ACCEPTED','REJECTED','UNKNOWN','COMPLETED','CANCELLED','EXPIRED') then
    return jsonb_build_object(
      'updated',false,'already_recorded',true,
      'attempt_state',v_request.mpesa_attempt_state,'settled',v_request.status='PAID'
    );
  end if;
  if v_request.mpesa_attempt_state <> 'REQUESTING' then
    raise exception 'MPESA_INITIATION_NOT_RESERVED';
  end if;

  if p_attempt_state='ACCEPTED' then
    if p_response_code <> 'INS-0' or v_tx is null or upper(v_tx)='N/A' then
      raise exception 'MPESA_SUCCESS_REQUIRES_TRANSACTION_ID';
    end if;
    v_result := public.confirm_mpesa_credit_purchase(
      v_request.payment_reference,v_tx,v_request.amount_mzn,'MZN',
      jsonb_build_object(
        'source','c2b_single_stage',
        'response_code',p_response_code,
        'conversation_id',nullif(trim(coalesce(p_conversation_id,'')),'')
      )
    );
    update public.credit_purchase_requests
    set mpesa_attempt_state='COMPLETED',
        provider_transaction_id=v_tx,
        mpesa_conversation_id=nullif(trim(coalesce(p_conversation_id,'')),''),
        mpesa_gateway_response_code=nullif(trim(coalesce(p_response_code,'')),''),
        mpesa_gateway_response_desc=nullif(trim(coalesce(p_response_desc,'')),''),
        updated_at=now()
    where id=p_request_id;
    return jsonb_build_object(
      'updated',true,'settled',true,'attempt_state','COMPLETED',
      'request_id',p_request_id,'credits_added',v_request.credits,
      'provider_transaction_id',v_tx,
      'already_processed',coalesce((v_result->>'already_processed')::boolean,false)
    );
  end if;

  update public.credit_purchase_requests
  set mpesa_attempt_state=p_attempt_state,
      provider_transaction_id=coalesce(v_tx,provider_transaction_id),
      mpesa_conversation_id=nullif(trim(coalesce(p_conversation_id,'')),''),
      mpesa_gateway_response_code=nullif(trim(coalesce(p_response_code,'')),''),
      mpesa_gateway_response_desc=nullif(trim(coalesce(p_response_desc,'')),''),
      status=case when p_attempt_state='REJECTED' then 'CANCELLED' else status end,
      updated_at=now()
  where id=p_request_id;

  return jsonb_build_object('updated',true,'settled',false,'attempt_state',p_attempt_state);
end
$function$;

revoke all on function public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text,text)
  from public,anon,authenticated;
grant execute on function public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text,text)
  to service_role;
