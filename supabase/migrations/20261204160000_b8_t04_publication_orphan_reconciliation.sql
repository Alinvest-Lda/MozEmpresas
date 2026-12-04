-- B8-T04: auditable Super Admin reconciliation for orphaned publication uploads.
-- Deletion is allowed only for unreferenced objects older than the 24-hour grace period.

create or replace function public.consume_admin_storage_rate_limit(
  p_scope text,
  p_limit integer,
  p_window_seconds integer
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_key_hash text;
  v_count integer;
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;

  if p_scope not in ('publication-orphan-scan', 'publication-orphan-cleanup')
    or p_limit not between 1 and 30
    or p_window_seconds not between 1 and 3600 then
    raise exception 'INVALID_RATE_LIMIT' using errcode = '22023';
  end if;

  v_key_hash := encode(extensions.digest('admin-storage:' || v_actor::text || ':' || p_scope, 'sha256'), 'hex');

  insert into public.public_rate_limits(key_hash, window_started_at, request_count, updated_at)
  values (v_key_hash, now(), 1, now())
  on conflict (key_hash) do update set
    request_count = case
      when public.public_rate_limits.window_started_at <= now() - (p_window_seconds * interval '1 second') then 1
      else public.public_rate_limits.request_count + 1
    end,
    window_started_at = case
      when public.public_rate_limits.window_started_at <= now() - (p_window_seconds * interval '1 second') then now()
      else public.public_rate_limits.window_started_at
    end,
    updated_at = now()
  returning request_count into v_count;

  return v_count <= p_limit;
end;
$function$;

revoke all on function public.consume_admin_storage_rate_limit(text, integer, integer) from public, anon;
grant execute on function public.consume_admin_storage_rate_limit(text, integer, integer) to authenticated;

create or replace function public.admin_list_publication_storage_orphans(p_limit integer default 500)
returns table(bucket_id text, storage_path text, created_at timestamptz, size_bytes bigint)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, storage, auth, pg_temp
as $function$
begin
  if auth.uid() is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = auth.uid() and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;

  return query
  select o.bucket_id,
         o.name,
         o.created_at,
         case when coalesce(o.metadata ->> 'size', '') ~ '^[0-9]+
end;
$function$;

revoke all on function public.admin_list_publication_storage_orphans(integer) from public, anon;
grant execute on function public.admin_list_publication_storage_orphans(integer) to authenticated;

create or replace function public.admin_log_publication_attachment_cleanup(
  p_bucket text,
  p_action text,
  p_storage_paths text[],
  p_deleted_count integer default 0
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;

  if p_bucket not in ('publication-media', 'listing-media')
    or p_action is null or p_action not in ('PUBLICATION_ATTACHMENT_ORPHAN_CLEANUP_REQUESTED', 'PUBLICATION_ATTACHMENT_ORPHANS_REMOVED')
    or coalesce(array_length(p_storage_paths, 1), 0) > 100
    or p_deleted_count not between 0 and 100 then
    raise exception 'INVALID_CLEANUP_AUDIT' using errcode = '22023';
  end if;

  insert into public.audit_logs(actor_id, action, resource_type, before_data, after_data)
  values (
    v_actor,
    p_action,
    'STORAGE_BUCKET',
    jsonb_build_object('bucket', p_bucket, 'storage_paths', coalesce(to_jsonb(p_storage_paths), '[]'::jsonb)),
    jsonb_build_object('deleted_count', p_deleted_count)
  );
end;
$function$;

revoke all on function public.admin_log_publication_attachment_cleanup(text, text, text[], integer) from public, anon;
grant execute on function public.admin_log_publication_attachment_cleanup(text, text, text[], integer) to authenticated;

drop policy if exists "publication media super admins can inspect objects" on storage.objects;
create policy "publication media super admins can inspect objects"
  on storage.objects for select to authenticated
  using (
    bucket_id in ('publication-media', 'listing-media')
    and exists (
      select 1 from public.platform_members pm
      where pm.user_id = (select auth.uid()) and pm.active = true and pm.role = 'super_admin'
    )
  );

drop policy if exists "publication media super admins can delete orphan objects" on storage.objects;
create policy "publication media super admins can delete orphan objects"
  on storage.objects for delete to authenticated
  using (
    bucket_id in ('publication-media', 'listing-media')
    and created_at < now() - interval '24 hours'
    and exists (
      select 1 from public.platform_members pm
      where pm.user_id = (select auth.uid()) and pm.active = true and pm.role = 'super_admin'
    )
    and (
      (bucket_id = 'publication-media' and not exists (
        select 1 from public.publication_attachments a where a.storage_path = storage.objects.name
      ))
      or
      (bucket_id = 'listing-media' and not exists (
        select 1 from public.listing_attachments a where a.storage_path = storage.objects.name
      ))
    )
  );

           then (o.metadata ->> 'size')::bigint
           else null
         end
  from storage.objects o
  where o.bucket_id in ('publication-media', 'listing-media')
    and o.created_at < now() - interval '24 hours'
    and (
      (o.bucket_id = 'publication-media' and not exists (
        select 1 from public.publication_attachments a where a.storage_path = o.name
      ))
      or
      (o.bucket_id = 'listing-media' and not exists (
        select 1 from public.listing_attachments a where a.storage_path = o.name
      ))
    )
  order by o.created_at asc
  limit greatest(1, least(coalesce(p_limit, 500), 501));
end;
$function$;

revoke all on function public.admin_list_publication_attachment_orphans(integer) from public, anon;
grant execute on function public.admin_list_publication_attachment_orphans(integer) to authenticated;

create or replace function public.admin_log_publication_attachment_cleanup(
  p_action text,
  p_storage_paths text[],
  p_deleted_count integer default 0
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;

  if p_action is null or p_action not in ('PUBLICATION_ATTACHMENT_ORPHAN_CLEANUP_REQUESTED', 'PUBLICATION_ATTACHMENT_ORPHANS_REMOVED')
    or coalesce(array_length(p_storage_paths, 1), 0) > 100
    or p_deleted_count not between 0 and 100 then
    raise exception 'INVALID_CLEANUP_AUDIT' using errcode = '22023';
  end if;

  insert into public.audit_logs(actor_id, action, resource_type, before_data, after_data)
  values (
    v_actor,
    p_action,
    'STORAGE_BUCKET',
    jsonb_build_object('bucket', 'publication-media', 'storage_paths', coalesce(to_jsonb(p_storage_paths), '[]'::jsonb)),
    jsonb_build_object('deleted_count', p_deleted_count)
  );
end;
$function$;

revoke all on function public.admin_log_publication_attachment_cleanup(text, text[], integer) from public, anon;
grant execute on function public.admin_log_publication_attachment_cleanup(text, text[], integer) to authenticated;

drop policy if exists "publication media super admins can inspect objects" on storage.objects;
create policy "publication media super admins can inspect objects"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'publication-media'
    and exists (
      select 1 from public.platform_members pm
      where pm.user_id = (select auth.uid()) and pm.active = true and pm.role = 'super_admin'
    )
  );

drop policy if exists "publication media super admins can delete orphan objects" on storage.objects;
create policy "publication media super admins can delete orphan objects"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'publication-media'
    and created_at < now() - interval '24 hours'
    and exists (
      select 1 from public.platform_members pm
      where pm.user_id = (select auth.uid()) and pm.active = true and pm.role = 'super_admin'
    )
    and not exists (
      select 1 from public.publication_attachments a
      where a.storage_path = storage.objects.name
    )
  );
