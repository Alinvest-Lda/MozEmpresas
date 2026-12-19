-- B8-T18: resolve slug collisions inside the same transaction as business + owner creation.
-- The database is the source of truth for uniqueness; client-side preflight checks are race-prone.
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
  v_actor uuid := (select auth.uid());
  v_business_id uuid;
  v_slug text := btrim(p_slug);
  v_attempt integer := 0;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED' using errcode = '42501';
  end if;
  if nullif(btrim(p_name), '') is null or nullif(v_slug, '') is null then
    raise exception 'BUSINESS_NAME_AND_SLUG_REQUIRED' using errcode = '22023';
  end if;

  loop
    v_business_id := null;
    insert into public.businesses (
      owner_id, name, slug, description, category_id, location, phone,
      email, website, logo_url, cover_url, is_public
    ) values (
      v_actor, btrim(p_name), v_slug, p_description, p_category_id, p_location,
      p_phone, p_email, p_website, p_logo_url, p_cover_url, coalesce(p_is_public, true)
    )
    on conflict do nothing
    returning id into v_business_id;

    exit when v_business_id is not null;
    v_attempt := v_attempt + 1;
    if v_attempt >= 5 then
      raise exception 'BUSINESS_SLUG_ALLOCATION_FAILED' using errcode = '23505';
    end if;
    v_slug := left(btrim(p_slug), 70) || '-' ||
      substr(replace(gen_random_uuid()::text, '-', ''), 1, 8);
  end loop;

  insert into public.business_members (business_id, user_id, role)
  values (v_business_id, v_actor, 'owner');

  return v_business_id;
end;
$function$;

revoke all on function public.create_business_with_owner(text,text,text,uuid,text,text,text,text,text,text,boolean)
  from public, anon, service_role;
grant execute on function public.create_business_with_owner(text,text,text,uuid,text,text,text,text,text,text,boolean)
  to authenticated;
