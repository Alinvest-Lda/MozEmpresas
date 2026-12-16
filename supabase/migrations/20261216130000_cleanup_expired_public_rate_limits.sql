-- Retain only active rate-limit keys; old keys no longer contribute to abuse controls.
-- This migration is safe to apply repeatedly and does not alter active counters.
create or replace function public.cleanup_expired_public_rate_limits(
  p_retention interval default interval '7 days'
)
returns bigint
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_deleted bigint;
begin
  if p_retention is null
     or p_retention < interval '1 day'
     or p_retention > interval '30 days' then
    raise exception 'invalid rate limit retention period' using errcode = '22023';
  end if;

  delete from public.public_rate_limits
  where updated_at < clock_timestamp() - p_retention;

  get diagnostics v_deleted = row_count;
  return v_deleted;
end;
$$;

revoke all on function public.cleanup_expired_public_rate_limits(interval) from public, anon, authenticated;
grant execute on function public.cleanup_expired_public_rate_limits(interval) to postgres, service_role;

do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron')
     and to_regprocedure('cron.schedule(text,text,text)') is not null then
    execute $schedule$
      select cron.schedule(
        'mozempresas-cleanup-public-rate-limits',
        '15 3 * * *',
        'select public.cleanup_expired_public_rate_limits(interval ''7 days'');'
      )
    $schedule$;
  end if;
end;
$$;
