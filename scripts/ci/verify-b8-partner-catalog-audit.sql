do $verify$
declare
  v_row public.partner_ad_catalog_price_audit%rowtype;
  v_count integer;
begin
  perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
  perform public.admin_update_partner_ad_product_credit_price(
    '11111111-1111-4111-8111-111111111111',40,'Actualização aprovada do preço'
  );

  select * into v_row
  from public.partner_ad_catalog_price_audit
  order by id desc limit 1;

  if v_row.actor_user_id <> '00000000-0000-4000-8000-000000000001'
     or v_row.before_credit_price <> 25
     or v_row.after_credit_price <> 40
     or v_row.reason <> 'Actualização aprovada do preço' then
    raise exception 'PARTNER_AD_CATALOG_PRICE_AUDIT_INVALID';
  end if;

  perform public.admin_update_partner_ad_product_credit_price(
    '11111111-1111-4111-8111-111111111111',null,'Desactivação do pagamento em créditos'
  );

  select count(*) into v_count from public.partner_ad_catalog_price_audit;
  if v_count <> 2 then raise exception 'PARTNER_AD_CATALOG_PRICE_AUDIT_COUNT_INVALID'; end if;

  if has_table_privilege('authenticated','public.partner_ad_catalog_price_audit','INSERT')
     or has_table_privilege('authenticated','public.partner_ad_catalog_price_audit','UPDATE')
     or has_table_privilege('authenticated','public.partner_ad_catalog_price_audit','DELETE')
     or not has_table_privilege('authenticated','public.partner_ad_catalog_price_audit','SELECT') then
    raise exception 'PARTNER_AD_CATALOG_PRICE_AUDIT_GRANTS_INVALID';
  end if;

  begin
    update public.partner_ad_catalog_price_audit set reason='tampered';
    raise exception 'PARTNER_AD_CATALOG_PRICE_AUDIT_UPDATE_WAS_ALLOWED';
  exception when check_violation then
    if sqlerrm <> 'PARTNER_AD_CATALOG_PRICE_AUDIT_IMMUTABLE' then raise; end if;
  end;

  begin
    delete from public.partner_ad_catalog_price_audit;
    raise exception 'PARTNER_AD_CATALOG_PRICE_AUDIT_DELETE_WAS_ALLOWED';
  exception when check_violation then
    if sqlerrm <> 'PARTNER_AD_CATALOG_PRICE_AUDIT_IMMUTABLE' then raise; end if;
  end;

  perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000099',true);
  begin
    perform public.admin_update_partner_ad_product_credit_price(
      '11111111-1111-4111-8111-111111111111',50,'Tentativa não autorizada'
    );
    raise exception 'PARTNER_AD_CATALOG_PRICE_UNAUTHORIZED_WRITE_ALLOWED';
  exception when others then
    if sqlerrm <> 'FORBIDDEN' then raise; end if;
  end;
end;
$verify$;
