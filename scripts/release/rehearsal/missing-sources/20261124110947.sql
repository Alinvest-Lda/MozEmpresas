-- Placeholder: the audit job confirms the real functions in production.
create table public.partner_operational_audit(
  id uuid primary key default gen_random_uuid(),account_id uuid not null,entity_type text not null,entity_id uuid not null,
  action text not null,actor_user_id uuid,before_state jsonb,after_state jsonb,reason text,created_at timestamptz not null default now());
alter table public.partner_operational_audit enable row level security;
create function public.admin_transition_partner_contract(p_contract_id uuid,p_status text,p_reason text,p_signed_document_path text default null) returns jsonb language sql security definer set search_path=public,pg_temp as $$ select '{}'::jsonb $$;
create function public.admin_update_partner_engagement(p_engagement_id uuid,p_status text,p_reason text,p_commercial_user_id uuid default null,p_operations_user_id uuid default null,p_due_at timestamptz default null) returns jsonb language sql security definer set search_path=public,pg_temp as $$ select '{}'::jsonb $$;
create function public.admin_update_partner_report_delivery(p_report_id uuid,p_status text,p_reason text,p_delivery_reference text default null) returns jsonb language sql security definer set search_path=public,pg_temp as $$ select '{}'::jsonb $$;
revoke all on public.partner_operational_audit from anon;
revoke all on function public.admin_transition_partner_contract(uuid,text,text,text),public.admin_update_partner_engagement(uuid,text,text,uuid,uuid,timestamptz),public.admin_update_partner_report_delivery(uuid,text,text,text) from public,anon;
