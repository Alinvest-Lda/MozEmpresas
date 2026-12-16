-- A failed notification must never undo a confirmed M-Pesa settlement.
create or replace function public.admin_confirm_business_promotion_mpesa_payment(
  p_promotion_id uuid,
  p_payment_reference text,
  p_amount_mzn numeric,
  p_notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_promotion public.business_promotions%rowtype;
  v_reference text:=nullif(trim(coalesce(p_payment_reference,'')),'');
  v_notes text:=nullif(trim(coalesce(p_notes,'')),'');
begin
  if auth.uid() is null or not public.is_super_admin() then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if p_promotion_id is null or v_reference is null or length(v_reference)<4 or length(v_reference)>160
    or p_amount_mzn is null or p_amount_mzn<=0 or p_amount_mzn>=1000000000000
    or length(coalesce(v_notes,''))>500 then
    raise exception 'INVALID_BUSINESS_AD_PAYMENT_EVIDENCE' using errcode='22023';
  end if;

  select * into v_promotion from public.business_promotions where id=p_promotion_id for update;
  if not found then raise exception 'PROMOTION_NOT_FOUND' using errcode='P0002'; end if;
  if v_promotion.status<>'PENDING' or v_promotion.payment_method<>'MPESA' or v_promotion.paid_at is not null then
    raise exception 'PROMOTION_NOT_AWAITING_MPESA_SETTLEMENT' using errcode='23514';
  end if;
  if v_promotion.price_mzn is null or p_amount_mzn<>v_promotion.price_mzn then
    raise exception 'BUSINESS_AD_PAYMENT_AMOUNT_MISMATCH' using errcode='23514';
  end if;

  insert into public.business_promotion_payment_confirmations(
    promotion_id,business_id,payment_reference,amount_mzn,payment_method,confirmed_by,notes
  ) values(
    v_promotion.id,v_promotion.business_id,v_reference,p_amount_mzn,'MPESA',auth.uid(),v_notes
  );

  update public.business_promotions
  set payment_reference=v_reference,paid_at=now(),updated_at=now()
  where id=v_promotion.id;

  begin
    insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
    select recipients.user_id,'ADVERTISING','Pagamento de publicidade confirmado',
      'O pagamento M-Pesa da campanha "'||left(v_promotion.title,120)||'" foi confirmado. A campanha aguarda activação administrativa.',
      'BUSINESS_PROMOTION',v_promotion.id
    from (
      select b.owner_id as user_id from public.businesses b where b.id=v_promotion.business_id
      union
      select bm.user_id from public.business_members bm
      where bm.business_id=v_promotion.business_id and bm.role in ('owner','admin','operator')
    ) recipients
    where recipients.user_id is not null;
  exception when others then
    perform public.record_notification_delivery_failure(
      'payments','admin_confirm_business_promotion_mpesa_payment',
      'BUSINESS_PROMOTION',v_promotion.id,SQLSTATE
    );
  end;

  return jsonb_build_object('promotion_id',v_promotion.id,'payment_reference',v_reference,
    'amount_mzn',p_amount_mzn,'paid_at',now(),'status','PENDING');
end;
$function$;
