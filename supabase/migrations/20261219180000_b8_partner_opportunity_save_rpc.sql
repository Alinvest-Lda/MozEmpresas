-- B8: partner opportunity create/edit must use one owner-checked transaction.
-- Direct UPDATE is intentionally unavailable under the owner-only RLS contract.
create or replace function public.partner_save_opportunity_f377(
  p_opportunity_id uuid,
  p_title text,
  p_type text,
  p_status text,
  p_description text,
  p_organization text,
  p_location text default null,
  p_opens_at timestamptz default null,
  p_closes_at timestamptz default null,
  p_requirements text default null
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare
  v_actor uuid:=auth.uid();
  v_account uuid:=public.current_partner_account_id();
  v_opportunity public.opportunities%rowtype;
  v_slug text;
begin
  if v_actor is null or v_account is null
     or public.current_partner_opportunity_role() <> 'owner' then
    raise exception 'PARTNER_OPPORTUNITY_FORBIDDEN' using errcode='42501';
  end if;

  if p_title is null or length(btrim(p_title))<4 or length(btrim(p_title))>180
     or p_description is null or length(btrim(p_description))<10 or length(btrim(p_description))>10000
     or p_organization is null or length(btrim(p_organization))<2 or length(btrim(p_organization))>180
     or p_type is null
     or p_status is null
     or p_type not in ('FUNDING','PROGRAM','YOUTH_INITIATIVE','TRAINING','ENTREPRENEUR_SUPPORT',
       'EXPORT_INTERNATIONAL','AWARD_SCHOLARSHIP','PARTNERSHIP','EXPRESSION_OF_INTEREST','INNOVATION_TECH')
     or p_status not in ('DRAFT','PUBLISHED','CLOSED','ARCHIVED')
     or (p_location is not null and length(btrim(p_location))>180)
     or (p_requirements is not null and length(btrim(p_requirements))>5000)
     or (p_opens_at is not null and p_closes_at is not null and p_closes_at<p_opens_at) then
    raise exception 'INVALID_PARTNER_OPPORTUNITY_INPUT' using errcode='22023';
  end if;

  if p_status='PUBLISHED' and (
    (p_opens_at is not null and p_opens_at>now())
    or (p_closes_at is not null and p_closes_at<=now())
  ) then
    raise exception 'OPPORTUNITY_OUTSIDE_PUBLICATION_WINDOW' using errcode='23514';
  end if;

  if p_opportunity_id is null then
    if p_status not in ('DRAFT','PUBLISHED') then
      raise exception 'INVALID_PARTNER_OPPORTUNITY_INPUT' using errcode='22023';
    end if;
    v_slug:=trim(both '-' from regexp_replace(lower(btrim(p_title)),'[^a-z0-9]+','-','g'));
    v_slug:=left(coalesce(nullif(v_slug,''),'oportunidade'),70)||'-'||substr(replace(gen_random_uuid()::text,'-',''),1,8);
    insert into public.opportunities(
      owner_id,partner_account_id,title,slug,type,status,description,organization,location,
      opens_at,closes_at,requirements
    ) values (
      v_actor,v_account,btrim(p_title),v_slug,p_type::public.opportunity_type,
      p_status::public.opportunity_status,btrim(p_description),btrim(p_organization),
      nullif(btrim(p_location),''),p_opens_at,p_closes_at,nullif(btrim(p_requirements),'')
    ) returning * into v_opportunity;
  else
    select * into v_opportunity
    from public.opportunities
    where id=p_opportunity_id and partner_account_id=v_account and owner_id=v_actor
    for update;
    if not found then raise exception 'OPPORTUNITY_NOT_FOUND' using errcode='P0002'; end if;

    if v_opportunity.status::text<>p_status and not (
      (v_opportunity.status::text='DRAFT' and p_status='PUBLISHED')
      or (v_opportunity.status::text='PUBLISHED' and p_status in ('CLOSED','ARCHIVED'))
      or (v_opportunity.status::text='CLOSED' and p_status='PUBLISHED')
      or (v_opportunity.status::text='ARCHIVED' and p_status='DRAFT')
    ) then
      raise exception 'INVALID_OPPORTUNITY_STATUS_TRANSITION' using errcode='23514';
    end if;

    update public.opportunities set
      title=btrim(p_title),type=p_type::public.opportunity_type,status=p_status::public.opportunity_status,
      description=btrim(p_description),organization=btrim(p_organization),
      location=nullif(btrim(p_location),''),opens_at=p_opens_at,closes_at=p_closes_at,
      requirements=nullif(btrim(p_requirements),''),updated_at=now()
    where id=p_opportunity_id
    returning * into v_opportunity;
  end if;

  return jsonb_build_object('id',v_opportunity.id,'slug',v_opportunity.slug,'status',v_opportunity.status::text);
end;
$function$;

revoke all on function public.partner_save_opportunity_f377(uuid,text,text,text,text,text,text,timestamptz,timestamptz,text)
  from public,anon,service_role;
grant execute on function public.partner_save_opportunity_f377(uuid,text,text,text,text,text,text,timestamptz,timestamptz,text)
  to authenticated;
