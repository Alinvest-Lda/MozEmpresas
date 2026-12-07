-- B8-T09: notification recipients may acknowledge a notification, but must
-- not rewrite its origin, content, target or resource reference through PostgREST.
create or replace function public.guard_notification_content_b8_t09()
returns trigger
language plpgsql
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  if new.id is distinct from old.id
     or new.user_id is distinct from old.user_id
     or new.type is distinct from old.type
     or new.title is distinct from old.title
     or new.body is distinct from old.body
     or new.resource_type is distinct from old.resource_type
     or new.resource_id is distinct from old.resource_id
     or new.created_at is distinct from old.created_at then
    raise exception 'NOTIFICATION_CONTENT_IMMUTABLE' using errcode='42501';
  end if;

  if old.read_at is not null and new.read_at is distinct from old.read_at then
    raise exception 'NOTIFICATION_READ_STATE_CANNOT_BE_REVERSED' using errcode='42501';
  end if;

  if new.read_at is null or new.read_at < old.created_at
     or new.read_at > now() + interval '5 minutes' then
    raise exception 'INVALID_NOTIFICATION_READ_TIMESTAMP' using errcode='22023';
  end if;

  return new;
end;
$function$;

revoke all on function public.guard_notification_content_b8_t09() from public, anon, authenticated, service_role;
drop trigger if exists guard_notification_content_b8_t09 on public.notifications;
create trigger guard_notification_content_b8_t09
before update on public.notifications
for each row execute function public.guard_notification_content_b8_t09();
