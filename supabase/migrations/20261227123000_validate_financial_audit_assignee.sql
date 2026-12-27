-- Restrict financial-audit issue assignment to active platform staff.
create or replace function public.admin_update_financial_audit_issue_f329(
  p_issue_key text,
  p_status text,
  p_resolution_note text default null,
  p_assigned_to uuid default null,
  p_evidence_reference text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_current jsonb;
  v_item jsonb;
begin
  if v_actor is null or not exists (
    select 1 from public.platform_members pm
    where pm.user_id = v_actor and pm.active = true and pm.role = 'super_admin'
  ) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;

  if p_issue_key is null or p_issue_key !~ '^[a-f0-9]{32}$'
     or p_status is null or p_status not in ('OPEN','IN_PROGRESS','RESOLVED','IGNORED') then
    raise exception 'INVALID_FINANCIAL_AUDIT_ACTION' using errcode = '22023';
  end if;
  if p_resolution_note is not null and length(trim(p_resolution_note)) > 3000 then
    raise exception 'NOTE_TOO_LONG' using errcode = '22023';
  end if;
  if p_evidence_reference is not null and length(trim(p_evidence_reference)) > 1000 then
    raise exception 'EVIDENCE_TOO_LONG' using errcode = '22023';
  end if;
  if p_assigned_to is not null and not exists (
    select 1 from public.platform_members pm
    where pm.user_id = p_assigned_to and pm.active = true
  ) then
    raise exception 'FINANCIAL_AUDIT_ASSIGNEE_NOT_ACTIVE_PLATFORM_STAFF' using errcode = '23514';
  end if;

  v_current := public.admin_financial_audit_f328();
  select x into v_item
  from jsonb_array_elements(coalesce(v_current->'issues','[]'::jsonb)) x
  where md5(coalesce(x->>'module','') || ':' ||
            coalesce(x->>'record_id','') || ':' ||
            coalesce(x->>'issue_code','')) = p_issue_key
  limit 1;
  if v_item is null then
    raise exception 'ISSUE_NOT_IN_CURRENT_AUDIT' using errcode = 'P0002';
  end if;

  insert into public.financial_audit_issue_actions(
    issue_key, issue_code, record_id, module, status, assigned_to,
    resolution_note, evidence_reference, updated_by, updated_at
  ) values (
    p_issue_key, v_item->>'issue_code', (v_item->>'record_id')::uuid,
    v_item->>'module', p_status, p_assigned_to,
    nullif(trim(p_resolution_note), ''), nullif(trim(p_evidence_reference), ''),
    v_actor, now()
  )
  on conflict(issue_key) do update set
    status = excluded.status,
    assigned_to = excluded.assigned_to,
    resolution_note = excluded.resolution_note,
    evidence_reference = excluded.evidence_reference,
    updated_by = excluded.updated_by,
    updated_at = now();

  return jsonb_build_object('ok', true, 'issue_key', p_issue_key, 'status', p_status);
end;
$function$;