-- B8-T14: keep business creation/owner membership and business/portfolio edits atomic.
create or replace function public.create_business_with_owner(
  p_name text,
  p_slug text,
  p_description text default null,
  p_category_id uuid default null,
  p_location text default null,
  p_phone text default null,
  p_email text default null,
  p_website text default null,
  p_logo_url text default null,
  p_cover_url text default null,
  p_is_public boolean default true
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_business_id uuid;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED' using errcode = '42501';
  end if;
  if nullif(btrim(p_name), '') is null or nullif(btrim(p_slug), '') is null then
    raise exception 'BUSINESS_NAME_AND_SLUG_REQUIRED' using errcode = '22023';
  end if;

  insert into public.businesses (
    owner_id, name, slug, description, category_id, location, phone,
    email, website, logo_url, cover_url, is_public
  ) values (
    v_actor, btrim(p_name), btrim(p_slug), p_description, p_category_id, p_location,
    p_phone, p_email, p_website, p_logo_url, p_cover_url, coalesce(p_is_public, true)
  )
  returning id into v_business_id;

  -- This row is required for the owner to appear in the business access model.
  -- Any failure rolls back the business insert in the same transaction.
  insert into public.business_members (business_id, user_id, role)
  values (v_business_id, v_actor, 'owner');

  return v_business_id;
end;
$function$;

revoke all on function public.create_business_with_owner(text,text,text,uuid,text,text,text,text,text,text,boolean)
  from public, anon, service_role;
grant execute on function public.create_business_with_owner(text,text,text,uuid,text,text,text,text,text,text,boolean)
  to authenticated;

create or replace function public.update_business_with_portfolio(
  p_business_id uuid,
  p_name text,
  p_description text,
  p_category_id uuid,
  p_location text,
  p_phone text,
  p_email text,
  p_website text,
  p_logo_url text,
  p_cover_url text,
  p_is_public boolean,
  p_portfolio jsonb
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_owner_id uuid;
  v_item jsonb;
  v_url text;
  v_title text;
  v_index integer := 0;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED' using errcode = '42501';
  end if;
  if nullif(btrim(p_name), '') is null then
    raise exception 'BUSINESS_NAME_REQUIRED' using errcode = '22023';
  end if;
  if p_portfolio is null or jsonb_typeof(p_portfolio) <> 'array'
     or jsonb_array_length(p_portfolio) > 5 then
    raise exception 'INVALID_BUSINESS_PORTFOLIO' using errcode = '22023';
  end if;

  for v_item in select value from jsonb_array_elements(p_portfolio)
  loop
    v_url := v_item->>'url';
    if jsonb_typeof(v_item) <> 'object'
       or jsonb_typeof(v_item->'url') <> 'string'
       or length(v_url) > 2048
       or v_url !~* '^https?://[^/@[:space:]]+([/?#].*)?$'
       or v_url ~ '[[:cntrl:]\\]' then
      raise exception 'INVALID_BUSINESS_PORTFOLIO_URL' using errcode = '22023';
    end if;
    if v_item ? 'title' and jsonb_typeof(v_item->'title') not in ('string','null') then
      raise exception 'INVALID_BUSINESS_PORTFOLIO_TITLE' using errcode = '22023';
    end if;
  end loop;

  select b.owner_id into v_owner_id
  from public.businesses b
  where b.id = p_business_id and b.archived_at is null
  for update;
  if not found then
    raise exception 'BUSINESS_NOT_FOUND_OR_ARCHIVED' using errcode = 'P0002';
  end if;

  if v_owner_id is distinct from v_actor and not exists (
    select 1 from public.business_members bm
    where bm.business_id = p_business_id
      and bm.user_id = v_actor
      and bm.role in ('owner','admin','operator')
  ) then
    raise exception 'BUSINESS_MANAGEMENT_FORBIDDEN' using errcode = '42501';
  end if;

  update public.businesses
  set name = btrim(p_name),
      description = p_description,
      category_id = p_category_id,
      location = p_location,
      phone = p_phone,
      email = p_email,
      website = p_website,
      logo_url = p_logo_url,
      cover_url = p_cover_url,
      is_public = coalesce(p_is_public, true),
      updated_at = now()
  where id = p_business_id;

  delete from public.business_portfolio_media
  where business_id = p_business_id;

  for v_item in select value from jsonb_array_elements(p_portfolio)
  loop
    v_url := v_item->>'url';
    v_title := nullif(btrim(v_item->>'title'), '');
    insert into public.business_portfolio_media (business_id, image_url, title, sort_order)
    values (p_business_id, v_url, v_title, v_index);
    v_index := v_index + 1;
  end loop;

  return true;
end;
$function$;

revoke all on function public.update_business_with_portfolio(uuid,text,text,uuid,text,text,text,text,text,text,boolean,jsonb)
  from public, anon, service_role;
grant execute on function public.update_business_with_portfolio(uuid,text,text,uuid,text,text,text,text,text,text,boolean,jsonb)
  to authenticated;
