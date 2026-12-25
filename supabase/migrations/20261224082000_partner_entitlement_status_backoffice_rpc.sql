-- Internal backoffice lifecycle RPC for partner entitlements.
-- Approval of exclusivity is deliberately separate from ordinary partner management.
-- Extend the immutable institutional audit vocabulary for entitlement lifecycle events.
alter table public.partner_relationship_audit
  drop constraint if exists partner_relationship_audit_entity_type_check;
alter table public.partner_relationship_audit
  add constraint partner_relationship_audit_entity_type_check
  check (entity_type in ('PARTNER_ACCOUNT','PARTNER_CONTACT','PARTNER_ENTITLEMENT'));

alter table public.partner_relationship_audit
  drop constraint if exists partner_relationship_audit_action_check;
alter table public.partner_relationship_audit
  add constraint partner_relationship_audit_action_check
  check (action in (
    'CREATED','UPDATED','SUSPENDED','REACTIVATED','CLOSED',
    'CONTACT_DEACTIVATED','CONTACT_REACTIVATED','DELETED',
    'ENTITLEMENT_STATUS_UPDATED'
  ));

create or replace function public.admin_update_partner_entitlement_status(
  p_entitlement_id uuid,
  p_status text,
  p_reason text
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_before jsonb;
  v_after jsonb;
  v_entitlement_type text;
  v_account_id uuid;
begin
  if v_actor is null then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;

  if p_entitlement_id is null
    or p_status is null
    or p_status not in ('ACTIVE','SUSPENDED','EXPIRED')
    or p_reason is null
    or length(trim(p_reason)) not between 8 and 500 then
    raise exception 'INVALID_PARTNER_ENTITLEMENT_UPDATE' using errcode='22023';
  end if;

  select to_jsonb(e),e.entitlement_type,e.account_id
    into v_before,v_entitlement_type,v_account_id
  from public.partner_entitlements e
  where e.id=p_entitlement_id
  for update;

  if not found then
    raise exception 'PARTNER_ENTITLEMENT_NOT_FOUND' using errcode='P0002';
  end if;

  if v_entitlement_type='EXCLUSIVITY' then
    if not public.has_platform_permission('partners.exclusivity.approve') then
      raise exception 'FORBIDDEN' using errcode='42501';
    end if;
  elsif not (
    public.has_platform_permission('partners.exclusivity.manage')
    or public.has_platform_permission('partners.exclusivity.approve')
  ) then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;

  if v_before->>'status'=p_status then
    return jsonb_build_object('id',p_entitlement_id,'account_id',v_account_id,'status_from',p_status,'status_to',p_status,'unchanged',true);
  end if;

  -- The lifecycle trigger validates the transition and requires a reason.
  perform set_config('app.partner_change_reason',trim(p_reason),true);

  update public.partner_entitlements
  set status=p_status
  where id=p_entitlement_id;

  select to_jsonb(e) into v_after
  from public.partner_entitlements e
  where e.id=p_entitlement_id;

  insert into public.partner_relationship_audit(
    entity_type,entity_id,account_id,actor_user_id,action,
    before_state,after_state,reason
  ) values (
    'PARTNER_ENTITLEMENT',p_entitlement_id,v_account_id,v_actor,
    'ENTITLEMENT_STATUS_UPDATED',v_before,v_after,trim(p_reason)
  );

  return jsonb_build_object(
    'id',p_entitlement_id,
    'account_id',v_account_id,
    'status_from',v_before->>'status',
    'status_to',p_status
  );
end;
$$;

revoke all on function public.admin_update_partner_entitlement_status(uuid,text,text)
  from public,anon;
grant execute on function public.admin_update_partner_entitlement_status(uuid,text,text)
  to authenticated;
