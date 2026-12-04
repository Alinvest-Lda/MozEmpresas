-- B8-T04: notify affected business owners after committed Super Admin governance events.
-- Administrative reasons remain private; only the resulting state change is disclosed.
create or replace function public.notify_business_governance_owner()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_business_name text;
begin
  select b.name into v_business_name
  from public.businesses b
  where b.id = new.business_id;

  if new.action = 'OWNERSHIP_TRANSFERRED' then
    if new.old_owner_id is not null
      and new.old_owner_id is distinct from new.new_owner_id
      and exists (select 1 from public.profiles p where p.id = new.old_owner_id) then
      insert into public.notifications(user_id, type, title, body, resource_type, resource_id)
      values (
        new.old_owner_id,
        'BUSINESS_GOVERNANCE',
        'Titularidade da empresa actualizada',
        'A titularidade de "' || left(coalesce(v_business_name, 'a empresa'), 120) || '" foi transferida para outro titular. Se precisar de esclarecimentos, contacte o suporte.',
        'BUSINESS',
        new.business_id
      );
    end if;

    if new.new_owner_id is not null
      and exists (select 1 from public.profiles p where p.id = new.new_owner_id) then
      insert into public.notifications(user_id, type, title, body, resource_type, resource_id)
      values (
        new.new_owner_id,
        'BUSINESS_GOVERNANCE',
        'Empresa atribuída à sua conta',
        'A empresa "' || left(coalesce(v_business_name, 'empresa'), 120) || '" foi associada à sua conta como titular. Consulte o seu painel para confirmar os dados.',
        'BUSINESS',
        new.business_id
      );
    end if;

  elsif new.action in ('VISIBILITY_CHANGED', 'BUSINESS_ARCHIVED', 'BUSINESS_RESTORED')
    and new.new_owner_id is not null
    and exists (select 1 from public.profiles p where p.id = new.new_owner_id) then
    insert into public.notifications(user_id, type, title, body, resource_type, resource_id)
    values (
      new.new_owner_id,
      'BUSINESS_GOVERNANCE',
      case new.action
        when 'VISIBILITY_CHANGED' then 'Visibilidade da empresa actualizada'
        when 'BUSINESS_ARCHIVED' then 'Empresa arquivada'
        else 'Empresa restaurada'
      end,
      case new.action
        when 'VISIBILITY_CHANGED' then
          'A visibilidade pública de "' || left(coalesce(v_business_name, 'a empresa'), 120) || '" foi alterada pela administração.'
        when 'BUSINESS_ARCHIVED' then
          'A empresa "' || left(coalesce(v_business_name, 'a empresa'), 120) || '" foi arquivada pela administração e deixou de estar visível no directório.'
        else
          'A empresa "' || left(coalesce(v_business_name, 'a empresa'), 120) || '" foi restaurada pela administração. A visibilidade pública deverá ser confirmada separadamente.'
      end,
      'BUSINESS',
      new.business_id
    );
  end if;

  return new;
end;
$function$;

revoke all on function public.notify_business_governance_owner() from public, anon, authenticated;

drop trigger if exists business_governance_owner_notification on public.business_admin_audit_log;
create trigger business_governance_owner_notification
after insert on public.business_admin_audit_log
for each row
execute function public.notify_business_governance_owner();
