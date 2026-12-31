create or replace function public.admin_financial_audit_f328() returns jsonb language sql stable security definer set search_path=public,pg_temp as $$ select '{"total_issues":0,"error_count":0,"warning_count":0,"issue_codes":{},"sample_limit":0,"issues":[]}'::jsonb $$;
revoke all on function public.admin_financial_audit_f328() from public,anon;
grant execute on function public.admin_financial_audit_f328() to authenticated,service_role;
