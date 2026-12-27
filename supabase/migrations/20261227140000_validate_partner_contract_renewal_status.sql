-- Reject NULL renewal status before writing renewal metadata.
create or replace function public.admin_update_partner_contract_renewal_f363(
  p_contract_id uuid,
  p_renewal_status text,
  p_renewal_due_on date,
  p_renewal_owner_user_id uuid,
  p_renewal_notes text
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_before public.partner_contracts%rowtype;
  v_after public.partner_contracts%rowtype;
  v_actor uuid := auth.uid();
begin
  if v_actor is null or not public.has_platform_permission('partners.contracts.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;

  if p_renewal_status is null or p_renewal_status not in (
    'NOT_REVIEWED','REVIEW_REQUIRED','IN_PROGRESS','RENEWED','NON_RENEWAL'
  ) then
    raise exception 'INVALID_RENEWAL_STATUS' using errcode='22023';
  end if;
  if p_renewal_notes is null or length(trim(p_renewal_notes)) not between 8 and 500 then
    raise exception 'RENEWAL_REASON_REQUIRED' using errcode='22023';
  end if;
  if p_renewal_status='IN_PROGRESS' and (p_renewal_due_on is null or p_renewal_due_on<current_date) then
    raise exception 'RENEWAL_DUE_DATE_REQUIRED' using errcode='22023';
  end if;
  if p_renewal_owner_user_id is not null and not exists(
    select 1 from public.platform_members pm
    where pm.user_id=p_renewal_owner_user_id and pm.active=true
  ) then
    raise exception 'RENEWAL_OWNER_NOT_ACTIVE' using errcode='22023';
  end if;

  select * into v_before from public.partner_contracts
  where id=p_contract_id for update;
  if not found then raise exception 'CONTRACT_NOT_FOUND' using errcode='P0002'; end if;
  if v_before.status not in ('ACTIVE','SUSPENDED') then
    raise exception 'CONTRACT_NOT_RENEWABLE' using errcode='22023';
  end if;

  perform set_config('app.partner_change_reason',trim(p_renewal_notes),true);
  update public.partner_contracts
  set renewal_status=p_renewal_status,
      renewal_due_on=p_renewal_due_on,
      renewal_owner_user_id=p_renewal_owner_user_id,
      renewal_notes=trim(p_renewal_notes),
      updated_at=now()
  where id=p_contract_id
  returning * into v_after;

  insert into public.partner_operational_audit(
    account_id,entity_type,entity_id,action,actor_user_id,before_state,after_state,reason
  ) values (
    v_after.account_id,'CONTRACT',v_after.id,'CONTRACT_RENEWAL_UPDATED',v_actor,
    jsonb_build_object('renewal_status',v_before.renewal_status,'renewal_due_on',v_before.renewal_due_on,
      'renewal_owner_user_id',v_before.renewal_owner_user_id,'renewal_notes',v_before.renewal_notes),
    jsonb_build_object('renewal_status',v_after.renewal_status,'renewal_due_on',v_after.renewal_due_on,
      'renewal_owner_user_id',v_after.renewal_owner_user_id,'renewal_notes',v_after.renewal_notes),
    trim(p_renewal_notes)
  );
end;
$function$;