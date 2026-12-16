do $verify$
declare
  v_config jsonb;
  v_definition text;
  v_default text;
begin
  select column_default into v_default
  from information_schema.columns
  where table_schema='private' and table_name='mpesa_gateway_config'
    and column_name='service_provider_code';
  if v_default not like '%902809%' then
    raise exception 'B8 shortcode default mismatch: %',v_default;
  end if;

  select column_default into v_default
  from information_schema.columns
  where table_schema='private' and table_name='mpesa_gateway_config'
    and column_name='sandbox_test_amount';
  if v_default not like '%500%' then
    raise exception 'B8 sandbox amount default mismatch: %',v_default;
  end if;

  perform set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
  insert into public.platform_members(user_id,role,active)
  values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','super_admin',true);

  v_config:=public.admin_get_mpesa_gateway_config();
  if v_config->>'configured'<>'false'
     or v_config->>'service_provider_code'<>'902809'
     or (v_config->>'sandbox_test_amount')::numeric<>500
     or v_config->>'environment'<>'sandbox'
     or coalesce((v_config->>'has_api_key')::boolean,true)
     or coalesce((v_config->>'has_public_key')::boolean,true) then
    raise exception 'B8 safe default configuration response mismatch: %',v_config;
  end if;

  select pg_get_functiondef(
    'private.admin_save_mpesa_gateway_config_internal(jsonb,text,text)'::regprocedure
  ) into v_definition;
  if position('mozempresas_mpesa_public_key' in v_definition)=0
     or position('mozempesas_mpesa_public_key' in v_definition)>0 then
    raise exception 'B8 vault secret name correction failed';
  end if;
end
$verify$;
