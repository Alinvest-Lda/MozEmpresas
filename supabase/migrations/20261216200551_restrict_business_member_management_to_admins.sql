-- Separate team administration from operational business management.
-- Operators retain their existing business-management scope but cannot change
-- membership roles or revoke access through direct PostgREST writes.

create schema if not exists private;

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
  union
  select bm.business_id
  from public.business_members bm
  where bm.user_id = (select auth.uid())
    and bm.role in ('owner','admin')
$function$;

revoke all on function private.user_administered_business_ids() from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.user_administered_business_ids() to authenticated;

drop policy if exists members_update_managers on public.business_members;
create policy members_update_managers
on public.business_members
for update to authenticated
using (
  business_id in (select private.user_administered_business_ids())
)
with check (
  business_id in (select private.user_administered_business_ids())
);

drop policy if exists members_delete_managers on public.business_members;
create policy members_delete_managers
on public.business_members
for delete to authenticated
using (
  role <> 'owner'
  and business_id in (select private.user_administered_business_ids())
);
