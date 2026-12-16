-- Custom GUCs are user-settable; only a SECURITY DEFINER RPC may set the
-- transaction marker accepted by the commerce-order trigger.
create or replace function public.guard_commerce_order_rpc_boundary_b8_t09()
returns trigger
language plpgsql
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_operation text := current_setting('mozempresas.commerce_order_write', true);
  v_actor uuid := auth.uid();
begin
  if current_user <> 'postgres' then
    raise exception 'COMMERCE_ORDER_MUTATION_REQUIRES_VALIDATED_RPC' using errcode='42501';
  end if;
  if v_actor is null then
    raise exception 'COMMERCE_ORDER_MUTATION_ACTOR_REQUIRED' using errcode='42501';
  end if;
  if tg_op = 'INSERT' then
    if v_operation is distinct from 'create' or new.buyer_user_id is distinct from v_actor then
      raise exception 'COMMERCE_ORDER_CREATION_REQUIRES_VALIDATED_RPC' using errcode='42501';
    end if;
    return new;
  elsif tg_op = 'UPDATE' then
    if v_operation = 'status' then
      if new.id is distinct from old.id
        or new.buyer_user_id is distinct from old.buyer_user_id
        or new.buyer_business_id is distinct from old.buyer_business_id
        or new.currency is distinct from old.currency
        or new.subtotal is distinct from old.subtotal
        or new.total is distinct from old.total
        or new.notes is distinct from old.notes
        or new.created_at is distinct from old.created_at
        or new.payment_status is distinct from old.payment_status
        or new.payment_reference is distinct from old.payment_reference
        or new.paid_at is distinct from old.paid_at
        or new.fulfillment_status is distinct from old.fulfillment_status
        or new.service_started_at is distinct from old.service_started_at
        or new.completed_at is distinct from old.completed_at
        or new.status is not distinct from old.status then
        raise exception 'INVALID_COMMERCE_ORDER_STATUS_MUTATION' using errcode='42501';
      end if;
      return new;
    elsif v_operation = 'progress' then
      if new.id is distinct from old.id
        or new.buyer_user_id is distinct from old.buyer_user_id
        or new.buyer_business_id is distinct from old.buyer_business_id
        or new.status is distinct from old.status
        or new.currency is distinct from old.currency
        or new.subtotal is distinct from old.subtotal
        or new.total is distinct from old.total
        or new.notes is distinct from old.notes
        or new.created_at is distinct from old.created_at then
        raise exception 'INVALID_COMMERCE_ORDER_PROGRESS_MUTATION' using errcode='42501';
      end if;
      return new;
    end if;
    raise exception 'COMMERCE_ORDER_UPDATE_REQUIRES_VALIDATED_RPC' using errcode='42501';
  end if;
  raise exception 'COMMERCE_ORDER_OPERATION_NOT_ALLOWED' using errcode='42501';
end;
$function$;

alter function public.create_commerce_order(uuid,uuid,numeric,text) security definer;
alter function public.create_commerce_order(uuid,uuid,numeric,text) set search_path = pg_catalog,public,auth,pg_temp;
alter function public.transition_commerce_order(uuid,text,text) security definer;
alter function public.transition_commerce_order(uuid,text,text) set search_path = pg_catalog,public,auth,pg_temp;
alter function public.update_commerce_order_progress(uuid,text,text,text) security definer;
alter function public.update_commerce_order_progress(uuid,text,text,text) set search_path = pg_catalog,public,auth,pg_temp;

revoke all on function public.create_commerce_order(uuid,uuid,numeric,text) from public,anon;
revoke all on function public.transition_commerce_order(uuid,text,text) from public,anon;
revoke all on function public.update_commerce_order_progress(uuid,text,text,text) from public,anon;
grant execute on function public.create_commerce_order(uuid,uuid,numeric,text) to authenticated;
grant execute on function public.transition_commerce_order(uuid,text,text) to authenticated;
grant execute on function public.update_commerce_order_progress(uuid,text,text,text) to authenticated;
