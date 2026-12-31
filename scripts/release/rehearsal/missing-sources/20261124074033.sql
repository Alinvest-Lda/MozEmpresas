create table public.financial_audit_issue_actions(
  issue_key text primary key,issue_code text,record_id uuid,module text,status text not null default 'OPEN',assigned_to uuid,
  resolution_note text,evidence_reference text,updated_by uuid,updated_at timestamptz not null default now());
alter table public.financial_audit_issue_actions enable row level security;
revoke all on public.financial_audit_issue_actions from anon,authenticated;
create function public.admin_financial_audit_actions_f329() returns jsonb language sql stable security definer set search_path=public,pg_temp as $$ select '{"audit_total":0,"audit_errors":0,"audit_warnings":0,"open_count":0,"in_progress_count":0,"resolved_count":0,"ignored_count":0,"issues":[]}'::jsonb $$;
create function public.admin_update_financial_audit_issue_f329(p_issue_key text,p_status text,p_resolution_note text default null,p_assigned_to uuid default null,p_evidence_reference text default null) returns jsonb language sql security definer set search_path=public,pg_temp as $$ select '{}'::jsonb $$;
revoke all on function public.admin_financial_audit_actions_f329(),public.admin_update_financial_audit_issue_f329(text,text,text,uuid,text) from public,anon;
