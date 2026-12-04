-- B8-T09: record Vault credential rotation flags without recording secret values or IDs.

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
begin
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
    actor_user_id, operation, before_config, after_config, changed_fields
  ) values (
    new.updated_by, tg_op, v_before, v_after, coalesce(v_changed, '{}')
  );

  return new;
end;
$function$;

revoke all on function private.capture_mpesa_gateway_config_change()
  from public, anon, authenticated, service_role;
