-- F3.73: serialize personal opportunity lifecycle transitions at the database boundary.
-- Publication is allowed only after attachment persistence has completed by the caller.
create or replace function public.owner_change_opportunity_status_f373(
  p_opportunity_id uuid,
  p_new_status text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_opportunity public.opportunities%rowtype;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED' using errcode = '42501';
  end if;
  if p_opportunity_id is null or p_new_status is null
     or p_new_status not in ('DRAFT','PUBLISHED','CLOSED','ARCHIVED') then
    raise exception 'INVALID_OPPORTUNITY_STATUS_INPUT' using errcode = '22023';
  end if;

  select * into v_opportunity
  from public.opportunities
  where id = p_opportunity_id
    and owner_id = v_actor
    and partner_account_id is null
  for update;

  if not found then
    raise exception 'OPPORTUNITY_FORBIDDEN' using errcode = '42501';
  end if;

  if v_opportunity.status::text = p_new_status then
    raise exception 'OPPORTUNITY_STATUS_UNCHANGED' using errcode = '23514';
  end if;

  if not (
    (v_opportunity.status::text = 'DRAFT' and p_new_status = 'PUBLISHED')
    or (v_opportunity.status::text = 'PUBLISHED' and p_new_status in ('CLOSED','ARCHIVED'))
    or (v_opportunity.status::text = 'CLOSED' and p_new_status in ('PUBLISHED','ARCHIVED'))
    or (v_opportunity.status::text = 'ARCHIVED' and p_new_status = 'DRAFT')
  ) then
    raise exception 'INVALID_OPPORTUNITY_STATUS_TRANSITION' using errcode = '23514';
  end if;

  if p_new_status = 'PUBLISHED' and (
    (v_opportunity.opens_at is not null and v_opportunity.opens_at > now())
    or (v_opportunity.closes_at is not null and v_opportunity.closes_at <= now())
  ) then
    raise exception 'OPPORTUNITY_OUTSIDE_PUBLICATION_WINDOW' using errcode = '23514';
  end if;

  update public.opportunities
  set status = p_new_status::public.opportunity_status,
      updated_at = now()
  where id = p_opportunity_id;

  return jsonb_build_object(
    'id', p_opportunity_id,
    'old_status', v_opportunity.status::text,
    'new_status', p_new_status
  );
end;
$function$;

revoke all on function public.owner_change_opportunity_status_f373(uuid,text)
  from public, anon, service_role;
grant execute on function public.owner_change_opportunity_status_f373(uuid,text)
  to authenticated;
