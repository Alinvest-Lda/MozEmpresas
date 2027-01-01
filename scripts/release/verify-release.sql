-- Read-only assertions on the released schema.
\set ON_ERROR_STOP on
begin read only;
do $verify$
declare v text;
begin
  select string_agg(oid::regclass::text,', ') into v from pg_class where relnamespace='public'::regnamespace and relkind='r' and not relrowsecurity;
  if v is not null then raise exception 'VERIFY_RLS_DISABLED: %',v; end if;
  select string_agg(oid::regprocedure::text,', ') into v from pg_proc p where pronamespace='public'::regnamespace and prosecdef
    and not exists(select 1 from unnest(coalesce(proconfig,'{}')) c where c like 'search_path=%');
  if v is not null then raise exception 'VERIFY_DEFINER_SEARCH_PATH: %',v; end if;
  select string_agg(oid::regprocedure::text,', ') into v from pg_proc where pronamespace in ('public'::regnamespace,'private'::regnamespace) and prosrc like '%request.jwt.claim.%';
  if v is not null then raise exception 'VERIFY_RETIRED_CLAIM_SETTING: %',v; end if;
  if has_function_privilege('anon','public.get_ad_decision(text,uuid,text,text,jsonb)','EXECUTE')
    or has_function_privilege('authenticated','public.fail_mpesa_platform_service_payment(text,text,text,timestamptz)','EXECUTE')
    or has_function_privilege('authenticated','public.finish_mpesa_credit_purchase_initiation(uuid,text,text,text,text,text)','EXECUTE')
    or has_function_privilege('authenticated','public.record_ad_delivery_event_f370(text,uuid,text,uuid,text,text,text,jsonb)','EXECUTE') then
    raise exception 'VERIFY_SERVER_ONLY_RPC_EXPOSED';
  end if;
  if exists(select 1 from storage.buckets where id in ('business-trust','partner-payment-proofs') and public) then
    raise exception 'VERIFY_PRIVATE_BUCKET_PUBLIC';
  end if;
  if exists(select 1 from pg_attribute where not attisdropped and ((attrelid='public.partner_accounts'::regclass and attname='portal_enabled')
    or (attrelid='public.partner_ad_products'::regclass and attname='credit_price'))) then
    raise exception 'VERIFY_RETIRED_PARTNER_COLUMNS_PRESENT';
  end if;
  select string_agg(oid::regprocedure::text,', ') into v from pg_proc where pronamespace in ('public'::regnamespace,'private'::regnamespace) and prosrc like '%portal_enabled%';
  if v is not null then raise exception 'VERIFY_RETIRED_PARTNER_COLUMN_READ: %',v; end if;
  if (select count(*) from public.business_trust_settings)<>3 or not exists(select 1 from public.platform_role_permissions where role='operations_manager') then
    raise exception 'VERIFY_REFERENCE_DATA_MISSING';
  end if;
  if not exists(select 1 from pg_db_role_setting s join pg_roles r on r.oid=s.setrole where r.rolname='authenticator' and 'pgrst.db_pre_request=public.enforce_second_factor'=any(s.setconfig)) then
    raise exception 'VERIFY_SECOND_FACTOR_NOT_ENFORCED';
  end if;
  raise notice 'VERIFY_RELEASE_OK';
end $verify$;
rollback;
