-- B8-T09: require an operator reason for M-Pesa configuration saves.
-- Keep the original Vault write implementation private and expose only a reasoned wrapper.

alter table private.mpesa_gateway_config_change_audit
  add column if not exists reason text not null
  default 'Alteração anterior à obrigatoriedade de justificação';

alter table private.mpesa_gateway_config_change_audit
  drop constraint if exists mpesa_gateway_config_change_audit_reason_check;
alter table private.mpesa_gateway_config_change_audit
  add constraint mpesa_gateway_config_change_audit_reason_check
  check (length(btrim(reason)) between 8 and 500);

create or replace function private.capture_mpesa_gateway_config_change()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, private, auth, pg_temp
as $function$
declare
  v_before jsonb;
  v_after jsonb;
  v_changed text[];
  v_reason text := nullif(btrim(current_setting('app.mpesa_config_change_reason', true)), '');
begin
  if v_reason is null or length(v_reason) < 8 or length(v_reason) > 500 then
    raise exception 'MPESA_CONFIGURATION_REASON_REQUIRED' using errcode = '22023';
  end if;

  v_after := to_jsonb(new) - array['api_key_secret_id', 'public_key_secret_id', 'updated_by'];
  if tg_op = 'UPDATE' then
    v_before := to_jsonb(old) - array['api_key_secret_id', 'public_key_secret_id', 'updated_by'];
    select coalesce(array_agg(entry.key order by entry.key), '{}')
      into v_changed
    from jsonb_each(v_after) as entry
    where v_before -> entry.key is distinct from entry.value;

    if old.api_key_secret_id is distinct from new.api_key_secret_id then
      v_changed := array_append(v_changed, 'api_key');
    end if;
    if old.public_key_secret_id is distinct from new.public_key_secret_id then
      v_changed := array_append(v_changed, 'public_key');
    end if;
  else
    v_before := null;
    select coalesce(array_agg(entry.key order by entry.key), '{}')
      into v_changed
    from jsonb_each(v_after) as entry;

    if new.api_key_secret_id is not null then
      v_changed := array_append(v_changed, 'api_key');
    end if;
    if new.public_key_secret_id is not null then
      v_changed := array_append(v_changed, 'public_key');
    end if;
  end if;

  insert into private.mpesa_gateway_config_change_audit(
    actor_user_id, operation, before_config, after_config, changed_fields, reason
  ) values (
    new.updated_by, tg_op, v_before, v_after, coalesce(v_changed, '{}'), v_reason
  );

  return new;
end;
$function$;

revoke all on function private.capture_mpesa_gateway_config_change()
  from public, anon, authenticated, service_role;

alter function public.admin_save_mpesa_gateway_config(jsonb, text, text)
  set schema private;
alter function private.admin_save_mpesa_gateway_config(jsonb, text, text)
  rename to admin_save_mpesa_gateway_config_internal;
revoke all on function private.admin_save_mpesa_gateway_config_internal(jsonb, text, text)
  from public, anon, authenticated, service_role;

create or replace function public.admin_save_mpesa_gateway_config(
  p_config jsonb,
  p_api_key text default null,
  p_public_key text default null,
  p_reason text default null
) returns jsonb
language plpgsql
security definer
set search_path = public, private, auth, pg_temp
as $function$
declare
  v_user uuid := auth.uid();
  v_reason text := nullif(btrim(p_reason), '');
begin
  if v_user is null or not exists (
    select 1 from public.platform_members
    where user_id = v_user and role = 'super_admin' and active = true
  ) then
    raise exception 'SUPER_ADMIN_REQUIRED';
  end if;

  if v_reason is null or length(v_reason) < 8 or length(v_reason) > 500 then
    raise exception 'INVALID_MPESA_CONFIGURATION_REASON';
  end if;

  perform set_config('app.mpesa_config_change_reason', v_reason, true);
  return private.admin_save_mpesa_gateway_config_internal(p_config, p_api_key, p_public_key);
end;
$function$;

revoke all on function public.admin_save_mpesa_gateway_config(jsonb, text, text, text)
  from public, anon;
grant execute on function public.admin_save_mpesa_gateway_config(jsonb, text, text, text)
  to authenticated;

drop function if exists public.admin_list_mpesa_gateway_config_changes(integer);
create function public.admin_list_mpesa_gateway_config_changes(p_limit integer default 30)
returns table (
  id bigint,
  actor_user_id uuid,
  operation text,
  before_config jsonb,
  after_config jsonb,
  changed_fields text[],
  reason text,
  changed_at timestamptz
)
language plpgsql
security definer
set search_path = public, private, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_limit integer := least(greatest(coalesce(p_limit, 30), 1), 100);
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN';
  end if;

  return query
  select a.id, a.actor_user_id, a.operation, a.before_config, a.after_config,
         a.changed_fields, a.reason, a.changed_at
  from private.mpesa_gateway_config_change_audit a
  order by a.id desc
  limit v_limit;
end;
$function$;

revoke all on function public.admin_list_mpesa_gateway_config_changes(integer)
  from public, anon;
grant execute on function public.admin_list_mpesa_gateway_config_changes(integer)
  to authenticated;
