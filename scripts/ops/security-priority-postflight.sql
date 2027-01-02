-- Post-migration assertions for the highest-risk authorization boundaries.
-- Read-only: this script must run after the approved forward migrations.
do $security_priority$
declare
  v_definition text;
begin
  if exists (select 1 from pg_policies where schemaname='public' and tablename='opportunities'
    and policyname='partner account managers manage opportunities') then
    raise exception 'SECURITY_POSTFLIGHT: partner managers still have direct opportunity mutation policy';
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='opportunities'
    and policyname='partner opportunities owner read' and cmd='SELECT'
    and position('current_partner_opportunity_role()' in coalesce(qual,''))>0
    and position('owner' in coalesce(qual,''))>0) then
    raise exception 'SECURITY_POSTFLIGHT: owner-scoped partner opportunity read policy is missing';
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='opportunities'
    and policyname='partner owners create opportunities' and cmd='INSERT'
    and position('owner' in coalesce(with_check,''))>0) then
    raise exception 'SECURITY_POSTFLIGHT: owner-only partner opportunity creation policy is missing';
  end if;
  if exists (select 1 from pg_policies where schemaname='public' and tablename='opportunity_applications'
    and policyname='partner managers update opportunity applications') then
    raise exception 'SECURITY_POSTFLIGHT: partner managers still have direct application mutation policy';
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='opportunity_applications'
    and policyname='partner opportunity applications owner read' and cmd='SELECT'
    and position('current_partner_opportunity_role()' in coalesce(qual,''))>0
    and position('owner' in coalesce(qual,''))>0) then
    raise exception 'SECURITY_POSTFLIGHT: owner-scoped partner application read policy is missing';
  end if;

  -- Retired in 20270102110000; where it still exists, no client role may call it.
  if to_regprocedure('public.respond_to_service_request_quote(uuid,text)') is not null
    and (has_function_privilege('anon',to_regprocedure('public.respond_to_service_request_quote(uuid,text)'),'EXECUTE')
    or has_function_privilege('authenticated',to_regprocedure('public.respond_to_service_request_quote(uuid,text)'),'EXECUTE')
    or has_function_privilege('public',to_regprocedure('public.respond_to_service_request_quote(uuid,text)'),'EXECUTE')) then
    raise exception 'SECURITY_POSTFLIGHT: legacy service quote RPC is still exposed';
  end if;
  if to_regprocedure('public.respond_to_service_request(uuid,text)') is null
    or not has_function_privilege('authenticated','public.respond_to_service_request(uuid,text)','EXECUTE') then
    raise exception 'SECURITY_POSTFLIGHT: current requester quote decision RPC is unavailable';
  end if;
  select lower(pg_get_functiondef('public.respond_to_service_request(uuid,text)'::regprocedure)) into v_definition;
  if position('quote_expires_at' in v_definition)=0 or position('now()' in v_definition)=0 then
    raise exception 'SECURITY_POSTFLIGHT: current quote decision RPC does not enforce quote expiry';
  end if;

  if has_function_privilege('anon','public.partner_access_claim(text,uuid)','EXECUTE')
    or has_function_privilege('public','public.partner_access_claim(text,uuid)','EXECUTE')
    or not has_function_privilege('authenticated','public.partner_access_claim(text,uuid)','EXECUTE') then
    raise exception 'SECURITY_POSTFLIGHT: partner claim grants are not authenticated-only';
  end if;
  if has_function_privilege('anon','public.partner_access_validate(text)','EXECUTE')
    or has_function_privilege('authenticated','public.partner_access_validate(text)','EXECUTE')
    or has_function_privilege('public','public.partner_access_validate(text)','EXECUTE')
    or not has_function_privilege('service_role','public.partner_access_validate(text)','EXECUTE') then
    raise exception 'SECURITY_POSTFLIGHT: partner token validation is not server-only';
  end if;

  if exists (select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.prosecdef and p.proconfig is null) then
    raise exception 'SECURITY_POSTFLIGHT: SECURITY DEFINER function without explicit search_path';
  end if;
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.prosecdef and has_function_privilege('anon',p.oid,'EXECUTE')) then
    raise exception 'SECURITY_POSTFLIGHT: anon can execute a public SECURITY DEFINER function';
  end if;
end;
$security_priority$;

-- RLS-without-policy is acceptable only when client roles have no direct table privileges.
do $deny_by_default$
begin
  if exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where c.relkind='r' and n.nspname in ('public','private') and c.relrowsecurity
      and not exists (select 1 from pg_policy p where p.polrelid=c.oid)
      and (has_table_privilege('anon',c.oid,'SELECT') or has_table_privilege('anon',c.oid,'INSERT')
        or has_table_privilege('anon',c.oid,'UPDATE') or has_table_privilege('anon',c.oid,'DELETE')
        or has_table_privilege('authenticated',c.oid,'SELECT') or has_table_privilege('authenticated',c.oid,'INSERT')
        or has_table_privilege('authenticated',c.oid,'UPDATE') or has_table_privilege('authenticated',c.oid,'DELETE'))
  ) then
    raise exception 'SECURITY_POSTFLIGHT: RLS table without policies has direct client privileges';
  end if;
end;
$deny_by_default$;
