-- Read-only. Existing rows that would make a release migration fail, and rows it changes.
-- Prints counts only: workflow logs of this repository are public.
\set ON_ERROR_STOP on
\pset footer off
begin read only;
select 'parceiros: sessões que serão terminadas' as impacto,count(*) as linhas from auth.sessions s join public.profiles p on p.id=s.user_id where p.user_type='parceiro'
union all select 'parceiros: acessos externos activos a desactivar',count(*) from public.partner_account_members where active
union all select 'parceiros: convites pendentes a revogar',count(*) from private.partner_access_grants where status='PENDING'
union all select 'publicidade: pedidos que recebem prazo de 24 horas',count(*) from public.advertising_requests where status='AWAITING_PAYMENT'
union all select 'publicidade: campanhas sem posição a corrigir',count(*) from public.business_promotions where slot is null and ad_product_id is not null and status in ('PENDING','ACTIVE','PAUSED')
union all select 'M-Pesa: configuração guardada (0 = por configurar)',count(*) from private.mpesa_gateway_config where configured
union all select 'pagamentos: compras de créditos por concluir',count(*) from public.credit_purchase_requests where status='PAYMENT_PENDING';
-- Tables no page uses: whether they hold rows decides if they can be retired.
select name as "tabela sem uso",case when to_regclass('public.'||name) is null then 'não existe'
  when (xpath('/row/c/text()',query_to_xml('select exists(select 1 from public.'||quote_ident(name)||') as c',false,true,'')))[1]::text='true' then 'com registos' else 'vazia' end as estado
from unnest(array['ad_product_target_options','ad_impressions','ad_interest_events','listing_categories','business_role_permissions','partner_document_access_audit','partner_account_members']) name;
do $preflight$
declare v_problem text; v_count bigint; v_all text:='';
begin
  for v_problem,v_count in
    select 'credit_purchase_requests.mpesa_msisdn fora de 84/85',count(*) from public.credit_purchase_requests where mpesa_msisdn is not null and mpesa_msisdn !~ '^2588[45][0-9]{7}$'
    union all select 'M-Pesa: número de teste fora de 84/85',count(*) from private.mpesa_gateway_config where sandbox_test_msisdn is not null and sandbox_test_msisdn !~ '^2588[45][0-9]{7}$'
    union all select 'platform_members.role desconhecido',count(*) from public.platform_members where role not in ('super_admin','system_admin','operations_manager','content_manager','commercial_manager','partnerships_manager','intelligence_analyst','auditor','admin','operator','support')
    union all select 'partner_relationship_audit.action fora da lista final',count(*) from public.partner_relationship_audit where action not in ('CREATED','UPDATED','SUSPENDED','REACTIVATED','CLOSED','CONTACT_DEACTIVATED','CONTACT_REACTIVATED','DELETED','ENTITLEMENT_STATUS_UPDATED')
    union all select 'sem super_admin activo',(select case when exists(select 1 from public.platform_members where role='super_admin' and active) then 0 else 1 end)
  loop
    if v_count>0 then v_all:=v_all||E'\n'||v_problem||': '||v_count; end if;
  end loop;
  if v_all<>'' then raise exception 'DATA_PREFLIGHT_BLOCKED%',v_all; end if;
  raise notice 'DATA_PREFLIGHT_OK';
end $preflight$;
rollback;
