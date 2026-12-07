do $verify$
declare
  v_audit public.partner_relationship_audit%rowtype;
  v_count integer;
begin
  perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
  perform public.admin_link_partner_business(
    '22222222-2222-4222-8222-222222222222',
    '11111111-1111-4111-8111-111111111111',
    'Associação validada pelo contrato'
  );

  select * into v_audit from public.partner_relationship_audit order by id desc limit 1;
  if v_audit.actor_user_id <> '00000000-0000-4000-8000-000000000001'
     or v_audit.before_state->>'business_id' is not null
     or v_audit.after_state->>'business_id' <> '11111111-1111-4111-8111-111111111111'
     or v_audit.reason <> 'Associação validada pelo contrato' then
    raise exception 'PARTNER_BUSINESS_LINK_AUDIT_INVALID';
  end if;

  begin
    perform public.admin_link_partner_business(
      '22222222-2222-4222-8222-222222222222',
      null,
      'curto'
    );
    raise exception 'PARTNER_BUSINESS_LINK_SHORT_REASON_ALLOWED';
  exception when others then
    if sqlerrm <> 'INVALID_PARTNER_BUSINESS_LINK' then raise; end if;
  end;

  begin
    perform public.admin_link_partner_business(
      '22222222-2222-4222-8222-222222222222',
      '11111111-1111-4111-8111-111111111111',
      'Associação repetida'
    );
    raise exception 'PARTNER_BUSINESS_LINK_NOOP_ALLOWED';
  exception when others then
    if sqlerrm <> 'UNCHANGED' then raise; end if;
  end;

  perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000099',true);
  begin
    perform public.admin_link_partner_business(
      '22222222-2222-4222-8222-222222222222',
      null,
      'Tentativa não autorizada'
    );
    raise exception 'PARTNER_BUSINESS_LINK_UNAUTHORIZED_WRITE_ALLOWED';
  exception when others then
    if sqlerrm <> 'FORBIDDEN' then raise; end if;
  end;

  select count(*) into v_count from public.partner_relationship_audit;
  if v_count <> 1 then raise exception 'PARTNER_BUSINESS_LINK_AUDIT_COUNT_INVALID'; end if;

  if to_regprocedure('public.admin_link_partner_business(uuid,uuid)') is not null then
    raise exception 'LEGACY_PARTNER_BUSINESS_LINK_RPC_STILL_EXISTS';
  end if;
end;
$verify$;
