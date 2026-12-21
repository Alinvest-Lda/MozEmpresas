-- F3.32/F3.33: production assertions for dedicated partner access and tenant scoping.
-- Read-only checks; safe to run against the production schema.
-- Function bodies are whitespace-normalized before matching so formatting changes
-- (line breaks, indentation, spaces around operators) cannot cause false failures.

do $partner_access_security$
declare
  v_claim text;
  v_validate text;
  v_create_current text;
  v_account_context text;
  v_ad_request text;
  v_payment_issue text;
  v_subscription_policy text;
  v_partner_read_rpc text;
  v_function record;
  v_function_body text;
begin
  if has_function_privilege('anon', 'public.partner_access_validate(text)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.partner_access_validate(text)', 'EXECUTE')
     or has_function_privilege('public', 'public.partner_access_validate(text)', 'EXECUTE') then
    raise exception 'Partner invite validation must remain server-only';
  end if;
  if not has_function_privilege('service_role', 'public.partner_access_validate(text)', 'EXECUTE') then
    raise exception 'Partner invite validation must remain available to the trusted server';
  end if;

  if has_function_privilege('anon', 'public.partner_access_create(text,text,timestamp with time zone)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.partner_access_create(text,text,timestamp with time zone)', 'EXECUTE') then
    raise exception 'Legacy unscoped partner invite creation must not be executable by client roles';
  end if;
  if not has_function_privilege('service_role', 'public.partner_access_create(text,text,timestamp with time zone)', 'EXECUTE') then
    raise exception 'Legacy invite wrapper must remain available only to trusted service operations';
  end if;
  if not has_function_privilege('authenticated', 'public.partner_access_create(text,text,timestamp with time zone,uuid)', 'EXECUTE') then
    raise exception 'Current account-bound invite RPC must remain executable by authenticated Super Admin sessions';
  end if;

  select regexp_replace(lower(pg_get_functiondef('public.partner_access_claim(text,uuid)'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_claim;
  if position('auth.uid()isnull' in v_claim)=0
     or position('p_user_idisdistinctfromauth.uid()' in v_claim)=0
     or position('g.expires_at>now()' in v_claim)=0
     or position('forupdate' in v_claim)=0
     or position('lower(u.email)=lower(v_email)' in v_claim)=0 then
    raise exception 'Partner claim is missing identity, expiry, email, or row-lock protection';
  end if;

  select regexp_replace(lower(pg_get_functiondef('public.partner_access_validate(text)'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_validate;
  if position('p_token_hash!~''^[a-f0-9]{64}$''' in v_validate)=0
     or position('g.status=''pending''' in v_validate)=0
     or position('g.expires_at>now()' in v_validate)=0 then
    raise exception 'Partner token validation is missing hash format, pending-state, or expiry checks';
  end if;

  select regexp_replace(lower(pg_get_functiondef('public.partner_access_create(text,text,timestamp with time zone,uuid)'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_create_current;
  if position('pm.role=''super_admin''' in v_create_current)=0
     or position('pm.active=true' in v_create_current)=0
     or position('auth.uid()' in v_create_current)=0 then
    raise exception 'Current partner invite creation is missing active Super Admin authorization';
  end if;

  select regexp_replace(lower(pg_get_functiondef('public.partner_account_context()'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_account_context;
  if position('m.user_id=auth.uid()' in v_account_context)=0
     or position('m.active=true' in v_account_context)=0
     or position('a.portal_enabled=true' in v_account_context)=0
     or position('count(*)fromeligible)=1' in v_account_context)=0 then
    raise exception 'Partner account context is missing active membership, portal, or single-account scoping';
  end if;

  select regexp_replace(lower(pg_get_functiondef('public.partner_ad_request(uuid,text,text,timestamp with time zone,timestamp with time zone,jsonb,text)'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_ad_request;
  if position('current_partner_account_id()' in v_ad_request)=0
     or position('current_partner_opportunity_role()' in v_ad_request)=0
     or position('in(''owner'',''manager'')' in v_ad_request)=0 then
    raise exception 'Partner ad request is missing account or role scoping';
  end if;

  select regexp_replace(lower(pg_get_functiondef('public.admin_issue_partner_ad_payment(uuid,text,numeric)'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_payment_issue;
  if position('pm.role=''super_admin''' in v_payment_issue)=0
     or position('forupdate' in v_payment_issue)=0
     or position('balance_credits=balance_credits-v_credits' in v_payment_issue)=0
     or position('insertintopublic.credit_transactions' in v_payment_issue)=0 then
    raise exception 'Partner ad payment issue is missing Super Admin, wallet lock, debit, or ledger controls';
  end if;

  select regexp_replace(lower(qual), '[[:space:]]+', '', 'g')
    into v_subscription_policy
  from pg_policies
  where schemaname='public'
    and tablename='platform_service_subscriptions'
    and policyname='service subscriptions owner read'
    and cmd='SELECT';
  if v_subscription_policy is null
     or position('is_super_admin()' in v_subscription_policy)=0
     or position('business_members' in v_subscription_policy)=0
     or position('businesses' in v_subscription_policy)=0 then
    raise exception 'Service subscription read policy must preserve tenant owners/managers and restrict platform-wide reads to Super Admin';
  end if;

  if has_function_privilege('anon', 'public.partner_account_members_list()', 'EXECUTE')
     or has_function_privilege('anon', 'public.partner_account_profile()', 'EXECUTE')
     or has_function_privilege('anon', 'public.partner_ad_campaign_metrics()', 'EXECUTE')
     or has_function_privilege('anon', 'public.partner_ad_campaigns_list()', 'EXECUTE')
     or has_function_privilege('anon', 'public.partner_ad_products_list()', 'EXECUTE')
     or has_function_privilege('anon', 'public.partner_entitlements_list()', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.partner_account_members_list()', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.partner_account_profile()', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.partner_ad_campaign_metrics()', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.partner_ad_campaigns_list()', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.partner_ad_products_list()', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.partner_entitlements_list()', 'EXECUTE') then
    raise exception 'Partner read RPC grants must deny anon and allow authenticated';
  end if;

  -- Tenant-scoped partner read RPCs: verify the active account context is
  -- part of each query. The product catalogue remains shared, while its
  -- account-dependent credit eligibility must be scoped to that context.
  select regexp_replace(lower(pg_get_functiondef('public.partner_account_members_list()'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_partner_read_rpc;
  if position('m.account_id=public.current_partner_account_id()' in v_partner_read_rpc)=0 then
    raise exception 'Partner members RPC is missing active account scoping';
  end if;

  select regexp_replace(lower(pg_get_functiondef('public.partner_account_profile()'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_partner_read_rpc;
  if position('a.id=public.current_partner_account_id()' in v_partner_read_rpc)=0 then
    raise exception 'Partner profile RPC is missing active account scoping';
  end if;

  select regexp_replace(lower(pg_get_functiondef('public.partner_ad_campaign_metrics()'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_partner_read_rpc;
  if position('c.account_id=public.current_partner_account_id()' in v_partner_read_rpc)=0 then
    raise exception 'Partner campaign metrics RPC is missing active account scoping';
  end if;

  select regexp_replace(lower(pg_get_functiondef('public.partner_ad_campaigns_list()'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_partner_read_rpc;
  if position('c.account_id=public.current_partner_account_id()' in v_partner_read_rpc)=0 then
    raise exception 'Partner campaigns RPC is missing active account scoping';
  end if;

  select regexp_replace(lower(pg_get_functiondef('public.partner_entitlements_list()'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_partner_read_rpc;
  if position('e.account_id=public.current_partner_account_id()' in v_partner_read_rpc)=0 then
    raise exception 'Partner entitlements RPC is missing active account scoping';
  end if;

  select regexp_replace(lower(pg_get_functiondef('public.partner_ad_products_list()'::regprocedure)), '[[:space:]]+', '', 'g')
    into v_partner_read_rpc;
  if position('wherep.active=true' in v_partner_read_rpc)=0
     or position('pa.id=public.current_partner_account_id()' in v_partner_read_rpc)=0 then
    raise exception 'Partner product catalogue or account-specific credit eligibility scoping is missing';
  end if;
  -- Static inventory guard for SECURITY DEFINER functions exposed to signed-in
  -- clients. This is a regression tripwire, not a substitute for semantic tests.
  for v_function in
    select p.oid, p.proname, p.prosecdef
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prosecdef
      and has_function_privilege('authenticated', p.oid, 'EXECUTE')
  loop
    v_function_body := lower(pg_get_functiondef(v_function.oid));
    if position('auth.uid()' in v_function_body) = 0
       and position('current_partner_account_id()' in v_function_body) = 0
       and position('current_partner_opportunity_role()' in v_function_body) = 0 then
      raise exception 'Authenticated SECURITY DEFINER RPC % has no recognised caller identity/context reference',
        v_function.proname;
    end if;

    if v_function.proname like 'admin\_%' escape '\'
       and (
         position('auth.uid()' in v_function_body) = 0
         or (
           position('platform_members' in v_function_body) = 0
           and position('is_super_admin()' in v_function_body) = 0
         )
       ) then
      raise exception 'Administrative SECURITY DEFINER RPC % is missing identity or platform-role guard references',
        v_function.proname;
    end if;
  end loop;

end;
$partner_access_security$;
