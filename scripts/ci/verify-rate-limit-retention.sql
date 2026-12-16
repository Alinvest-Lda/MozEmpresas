insert into public.public_rate_limits(key_hash, window_started_at, request_count, updated_at)
values
  (repeat('a',64), now() - interval '8 days', 1, now() - interval '8 days'),
  (repeat('b',64), now(), 2, now())
on conflict (key_hash) do update set
  window_started_at = excluded.window_started_at,
  request_count = excluded.request_count,
  updated_at = excluded.updated_at;

do $$
declare
  v_deleted bigint;
begin
  v_deleted := public.cleanup_expired_public_rate_limits(interval '7 days');
  if v_deleted <> 1 then
    raise exception 'expected one expired rate-limit row to be deleted, got %', v_deleted;
  end if;
  if exists (select 1 from public.public_rate_limits where key_hash = repeat('a',64)) then
    raise exception 'expired rate-limit row was not deleted';
  end if;
  if not exists (select 1 from public.public_rate_limits where key_hash = repeat('b',64)) then
    raise exception 'active rate-limit row was deleted';
  end if;
  begin
    perform public.cleanup_expired_public_rate_limits(interval '12 hours');
    raise exception 'invalid retention period was accepted';
  exception when sqlstate '22023' then
    null;
  end;
end;
$$;
