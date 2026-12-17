-- B8-T13: archived businesses must not retain team-administration RLS scope.
-- Server actions already reject archived businesses; enforce the same invariant
-- in the private membership-scope function used by PostgREST policies.

create or replace function private.user_administered_business_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $function$
  select b.id
  from public.businesses b
  where b.owner_id = (select auth.uid())
    and b.archived_at is null
  union
  select bm.business_id
  from public.business_members bm
  join public.businesses b on b.id = bm.business_id
  where bm.user_id = (select auth.uid())
    and bm.role in ('owner','admin')
    and b.archived_at is null
$function$;

revoke all on function private.user_administered_business_ids() from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.user_administered_business_ids() to authenticated;
