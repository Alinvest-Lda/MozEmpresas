-- B8-T17: route self-service business archival through one database-enforced lifecycle operation.
-- SECURITY INVOKER deliberately preserves the caller's RLS boundary.
create or replace function public.archive_business(p_business_id uuid)
returns boolean
language plpgsql
security invoker
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := (select auth.uid());
  v_archived integer;
begin
  if v_actor is null then
    raise exception 'AUTHENTICATION_REQUIRED' using errcode = '42501';
  end if;
  if p_business_id is null then
    raise exception 'BUSINESS_ID_REQUIRED' using errcode = '22023';
  end if;

  update public.businesses
  set archived_at = statement_timestamp(),
      is_public = false,
      updated_at = statement_timestamp()
  where id = p_business_id
    and owner_id = v_actor
    and archived_at is null;

  get diagnostics v_archived = row_count;
  return v_archived = 1;
end;
$function$;

revoke all on function public.archive_business(uuid) from public, anon;
grant execute on function public.archive_business(uuid) to authenticated;
