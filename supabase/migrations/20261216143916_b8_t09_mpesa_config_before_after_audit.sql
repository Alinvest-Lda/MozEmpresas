-- B8-T09: immutable, secret-free before/after audit for every M-Pesa config write.
-- The existing audit stores actor/environment/field names; this ledger adds safe
-- configuration snapshots without ever copying Vault secret values or secret IDs.

create table if not exists private.mpesa_gateway_config_change_audit (
  id bigint generated always as identity primary key,
  actor_user_id uuid,
  operation text not null check (operation in ('INSERT', 'UPDATE')),
  before_config jsonb,
  after_config jsonb not null,
  changed_fields text[] not null default '{}',
  changed_at timestamptz not null default now(),
  constraint mpesa_gateway_config_change_audit_snapshot_object_check
    check (jsonb_typeof(after_config) = 'object'
      and (before_config is null or jsonb_typeof(before_config) = 'object'))
);

alter table private.mpesa_gateway_config_change_audit enable row level security;
revoke all on private.mpesa_gateway_config_change_audit
  from public, anon, authenticated, service_role;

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
  -- Secret values are held by Vault, and secret identifiers are intentionally
  -- excluded as well. These snapshots contain only operational configuration.
  v_after := to_jsonb(new) - array['api_key_secret_id', 'public_key_secret_id', 'updated_by'];
  if tg_op = 'UPDATE' then
    v_before := to_jsonb(old) - array['api_key_secret_id', 'public_key_secret_id', 'updated_by'];
    select coalesce(array_agg(entry.key order by entry.key), '{}')
      into v_changed
    from jsonb_each(v_after) as entry
    where v_before -> entry.key is distinct from entry.value;
  else
    v_before := null;
    select coalesce(array_agg(entry.key order by entry.key), '{}')
      into v_changed
    from jsonb_each(v_after) as entry;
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

drop trigger if exists capture_mpesa_gateway_config_change_trigger
  on private.mpesa_gateway_config;
create trigger capture_mpesa_gateway_config_change_trigger
after insert or update on private.mpesa_gateway_config
for each row execute function private.capture_mpesa_gateway_config_change();

create or replace function private.prevent_mpesa_gateway_config_change_audit_mutation()
returns trigger
language plpgsql
security invoker
set search_path = pg_catalog, private, pg_temp
as $function$
begin
  raise exception 'MPESA_CONFIGURATION_AUDIT_IMMUTABLE'
    using errcode = '23514';
end;
$function$;

revoke all on function private.prevent_mpesa_gateway_config_change_audit_mutation()
  from public, anon, authenticated, service_role;

drop trigger if exists mpesa_gateway_config_change_audit_immutable
  on private.mpesa_gateway_config_change_audit;
create trigger mpesa_gateway_config_change_audit_immutable
before update or delete on private.mpesa_gateway_config_change_audit
for each row execute function private.prevent_mpesa_gateway_config_change_audit_mutation();
