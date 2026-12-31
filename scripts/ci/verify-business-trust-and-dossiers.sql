-- Behavioural checks: paid verification, certification and dossiers, and free configuration.
-- Runs inside a transaction that is rolled back.
begin;
create function pg_temp.act(p uuid) returns void language sql as $$select set_config('request.jwt.claim.sub',coalesce(p::text,''),true)$$;
create function pg_temp.ok(p boolean,m text) returns void language plpgsql as $$begin if p is not true then raise exception 'FAILED: %',m; end if; end$$;
create function pg_temp.refused(q text,m text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then
    if position(m in sqlerrm)=0 then raise exception 'FAILED: expected %, got % for %',m,sqlerrm,q; end if; return;
  end;
  raise exception 'FAILED: expected % for %',m,q;
end$$;
create temp table v(k text primary key,id uuid);
create function pg_temp.g(p text) returns uuid language sql stable as $$select id from v where k=p$$;
grant all on v to authenticated,anon;

insert into auth.users(id,email) values
 ('d1000000-0000-4000-8000-000000000001','ts@example.test'),('d1000000-0000-4000-8000-000000000002','to@example.test'),
 ('d1000000-0000-4000-8000-000000000003','tc@example.test'),('d1000000-0000-4000-8000-000000000004','ta@example.test'),
 ('d1000000-0000-4000-8000-000000000011','tb1@example.test'),('d1000000-0000-4000-8000-000000000012','tb2@example.test');
insert into public.profiles(id,full_name,user_type) select id,email,'empresa' from auth.users where id::text like 'd1000000%' on conflict(id) do nothing;
insert into public.platform_members(user_id,role,active) values
 ('d1000000-0000-4000-8000-000000000001','super_admin',true),('d1000000-0000-4000-8000-000000000002','operations_manager',true),
 ('d1000000-0000-4000-8000-000000000003','content_manager',true),('d1000000-0000-4000-8000-000000000004','commercial_manager',true);
insert into public.businesses(id,owner_id,name,slug,is_public) values
 ('d2000000-0000-4000-8000-000000000001','d1000000-0000-4000-8000-000000000011','Empresa Um','trust-um',true),
 ('d2000000-0000-4000-8000-000000000002','d1000000-0000-4000-8000-000000000012','Empresa Dois','trust-dois',true),
 ('d2000000-0000-4000-8000-000000000003','d1000000-0000-4000-8000-000000000002','Empresa da Revisora','trust-tres',true);
insert into public.platform_services(id,slug,name,description,category,price,billing,active) values
 ('d3000000-0000-4000-8000-000000000001','t-ver','Verificação','Descrição','Confiança',600,'ONE_TIME',true),
 ('d3000000-0000-4000-8000-000000000002','t-cert','Certificação','Descrição','Confiança',900,'ONE_TIME',true),
 ('d3000000-0000-4000-8000-000000000003','t-dos','Dossier','Descrição','Confiança',300,'ONE_TIME',true),
 ('d3000000-0000-4000-8000-000000000004','t-conf','Configuração','Descrição','Presença',200,'ONE_TIME',true),
 ('d3000000-0000-4000-8000-000000000005','t-men','Mensal','Descrição','Presença',200,'MONTHLY',true);
insert into public.business_credit_wallets(id,business_id,balance_credits)
 select gen_random_uuid(),b.id,10000 from public.businesses b where b.id::text like 'd2000000%' and not exists(select 1 from public.business_credit_wallets w where w.business_id=b.id);
update public.business_credit_wallets set balance_credits=10000 where business_id::text like 'd2000000%';
create function pg_temp.file(p text) returns text language sql as $$insert into storage.objects(bucket_id,name) values('business-trust',p) returning name$$;
create function pg_temp.balance(p uuid) returns integer language sql as $$select balance_credits from public.business_credit_wallets where business_id=p$$;
create function pg_temp.pay(p_request uuid) returns uuid language plpgsql as $$
declare r public.business_trust_requests%rowtype; begin select * into r from public.business_trust_requests where id=p_request;
 return public.purchase_platform_service_with_credits(r.service_id,r.business_id,auth.uid(),r.payment_key); end$$;

-- Nothing is on sale until the back office maps the catalogue.
select pg_temp.act('d1000000-0000-4000-8000-000000000011');
select pg_temp.refused($$select public.create_business_trust_request('d2000000-0000-4000-8000-000000000001','VERIFIED')$$,'TRUST_SERVICE_NOT_AVAILABLE');
select pg_temp.refused($$select public.admin_save_business_trust_setting('VERIFIED','d3000000-0000-4000-8000-000000000001','{}',null,'Tentativa indevida')$$,'FORBIDDEN');
select pg_temp.act('d1000000-0000-4000-8000-000000000002');
select pg_temp.refused($$select public.admin_save_business_trust_setting('VERIFIED','d3000000-0000-4000-8000-000000000001','{}',null,'Tentativa indevida')$$,'FORBIDDEN');
select pg_temp.act('d1000000-0000-4000-8000-000000000004');
select pg_temp.refused($$select public.admin_save_business_trust_setting('VERIFIED','d3000000-0000-4000-8000-000000000005','{}',null,'Serviço mensal não serve')$$,'TRUST_SERVICE_NOT_ELIGIBLE');
select public.admin_save_business_trust_setting('VERIFIED','d3000000-0000-4000-8000-000000000001',array['Alvará',' NUIT ',''],365,'Configuração inicial');
select public.admin_save_business_trust_setting('CERTIFIED','d3000000-0000-4000-8000-000000000002',array['Certificado'],null,'Configuração inicial');
select public.admin_save_business_trust_setting('DOSSIER','d3000000-0000-4000-8000-000000000003','{}',null,'Configuração inicial');
select pg_temp.ok((select checklist=array['Alvará','NUIT'] from public.business_trust_settings where kind='VERIFIED'),'checklist is trimmed');
select pg_temp.ok((select count(*)=3 from public.platform_catalogue_audit_log where kind='TRUST_SETTING'),'settings are audited');
select public.admin_set_service_configuration_flag('d3000000-0000-4000-8000-000000000004',true,'É serviço de configuração');
select pg_temp.refused($$select public.admin_set_service_configuration_flag('d3000000-0000-4000-8000-000000000001',true,'Não pode ser gratuito')$$,'TRUST_SERVICE_NOT_ELIGIBLE');

-- Status cannot be handed out without a paid and approved request.
select pg_temp.refused($$select public.admin_set_business_special_tag('d2000000-0000-4000-8000-000000000001','partner','active','Sem ser super admin')$$,'FORBIDDEN');
select pg_temp.act('d1000000-0000-4000-8000-000000000001');
select pg_temp.refused($$select public.admin_set_business_special_tag('d2000000-0000-4000-8000-000000000001','verified','active','Atalho sem pagamento')$$,'APPROVED_REQUEST_REQUIRED');

-- Payment: only through the request, once.
select pg_temp.act('d1000000-0000-4000-8000-000000000011');
select pg_temp.refused($$select public.create_business_trust_request('d2000000-0000-4000-8000-000000000002','VERIFIED')$$,'FORBIDDEN');
select pg_temp.refused($$select public.purchase_platform_service_with_credits('d3000000-0000-4000-8000-000000000001','d2000000-0000-4000-8000-000000000001',auth.uid(),gen_random_uuid())$$,'TRUST_REQUEST_REQUIRED');
select pg_temp.ok(pg_temp.balance('d2000000-0000-4000-8000-000000000001')=10000,'refused purchase leaves the wallet intact');
insert into v select 'ver',public.create_business_trust_request('d2000000-0000-4000-8000-000000000001','VERIFIED');
select pg_temp.ok(public.create_business_trust_request('d2000000-0000-4000-8000-000000000001','VERIFIED')=pg_temp.g('ver'),'one open request per status');
select pg_temp.refused(format($$select public.attach_business_trust_document(%L,'d2000000-0000-4000-8000-000000000001/a.pdf','a.pdf')$$,pg_temp.g('ver')),'TRUST_REQUEST_NOT_EDITABLE');
insert into v select 'ord',pg_temp.pay(pg_temp.g('ver'));
select pg_temp.ok(pg_temp.pay(pg_temp.g('ver'))=pg_temp.g('ord'),'payment retry returns the same order');
select pg_temp.ok(pg_temp.balance('d2000000-0000-4000-8000-000000000001')=9400,'charged exactly once');
select pg_temp.ok((select status='DOCUMENTS_PENDING' and order_id=pg_temp.g('ord') from public.business_trust_requests where id=pg_temp.g('ver')),'payment opens document collection');
select pg_temp.refused(format($$select public.cancel_business_trust_request(%L)$$,pg_temp.g('ver')),'TRUST_REQUEST_NOT_CANCELLABLE');

-- Documents and private storage.
select pg_temp.refused(format($$select public.submit_business_trust_request(%L)$$,pg_temp.g('ver')),'TRUST_DOCUMENTS_REQUIRED');
select pg_temp.file('d2000000-0000-4000-8000-000000000001/alvara.pdf'),pg_temp.file('d2000000-0000-4000-8000-000000000001/nuit.pdf'),
  pg_temp.file('d2000000-0000-4000-8000-000000000002/alheio.pdf');
select pg_temp.refused(format($$select public.attach_business_trust_document(%L,'d2000000-0000-4000-8000-000000000002/alheio.pdf','x.pdf')$$,pg_temp.g('ver')),'INVALID_TRUST_DOCUMENT');
insert into v select 'doc',public.attach_business_trust_document(pg_temp.g('ver'),'d2000000-0000-4000-8000-000000000001/alvara.pdf','alvara.pdf',
  (select id from public.business_trust_checklist_items where request_id=pg_temp.g('ver') and label='Alvará'));
select pg_temp.refused(format($$select public.submit_business_trust_request(%L)$$,pg_temp.g('ver')),'CHECKLIST_INCOMPLETE');
set local role authenticated;
select pg_temp.ok(public.can_use_business_trust_file('d2000000-0000-4000-8000-000000000001/novo.pdf','INSERT'),'company uploads to its own folder');
select pg_temp.ok(not public.can_use_business_trust_file('d2000000-0000-4000-8000-000000000001/entregas/novo.pdf','INSERT'),'company cannot upload deliverables');
select pg_temp.ok(not public.can_use_business_trust_file('d2000000-0000-4000-8000-000000000001/alvara.pdf','DELETE'),'linked evidence cannot be deleted');
select pg_temp.ok((select count(*)=2 from storage.objects where bucket_id='business-trust'),'company sees only its files');
select pg_temp.refused($$update public.business_trust_requests set status='APPROVED'$$,'permission denied');
select pg_temp.refused($$insert into public.business_special_tags(business_id,tag_key,reason) values('d2000000-0000-4000-8000-000000000001','verified','x')$$,'permission denied');
select pg_temp.act('d1000000-0000-4000-8000-000000000012');
select pg_temp.ok((select count(*)=0 from public.business_trust_requests) and (select count(*)=0 from public.business_trust_documents) and (select count(*)=0 from public.business_trust_events),'other companies see nothing');
select pg_temp.refused(format($$select public.open_business_trust_document(%L)$$,pg_temp.g('doc')),'FORBIDDEN');
select pg_temp.act('d1000000-0000-4000-8000-000000000003');
select pg_temp.ok((select count(*)=0 from public.business_trust_documents),'content staff cannot read evidence');
reset role;
select pg_temp.act('d1000000-0000-4000-8000-000000000011');
select public.submit_business_trust_request(pg_temp.g('ver'),'O NUIT será enviado depois da renovação.');
select pg_temp.ok((select count(*)=3 from public.notifications where type='BUSINESS_TRUST' and resource_type='BUSINESS_TRUST_REVIEW'),'reviewers are notified');

-- Review.
select pg_temp.refused(format($$select public.admin_decide_business_trust_request(%L,'APPROVE','Aprovação pela própria empresa')$$,pg_temp.g('ver')),'FORBIDDEN');
select pg_temp.act('d1000000-0000-4000-8000-000000000003');
select pg_temp.refused(format($$select public.admin_decide_business_trust_request(%L,'APPROVE','Sem permissão para isto')$$,pg_temp.g('ver')),'FORBIDDEN');
select pg_temp.act('d1000000-0000-4000-8000-000000000002');
select pg_temp.ok(public.open_business_trust_document(pg_temp.g('doc')) like '%alvara.pdf','reviewer opens evidence');
select pg_temp.ok((select count(*)=1 from public.business_trust_events where event_type='DOCUMENT_OPENED' and actor_user_id=auth.uid()),'opening is recorded');
select pg_temp.refused(format($$select public.admin_decide_business_trust_request(%L,'DELIVER','Acção de outro serviço')$$,pg_temp.g('ver')),'INVALID_TRUST_TRANSITION');
select public.admin_decide_business_trust_request(pg_temp.g('ver'),'REQUEST_DOCUMENTS','Falta o comprovativo do NUIT.');
select pg_temp.act('d1000000-0000-4000-8000-000000000011');
select public.attach_business_trust_document(pg_temp.g('ver'),'d2000000-0000-4000-8000-000000000001/nuit.pdf','nuit.pdf',
  (select id from public.business_trust_checklist_items where request_id=pg_temp.g('ver') and label='NUIT'));
select public.submit_business_trust_request(pg_temp.g('ver'));
select pg_temp.refused($$select public.create_business_trust_request('d2000000-0000-4000-8000-000000000001','DOSSIER','{}')$$,'TRUST_STATUS_REQUIRED');
select pg_temp.act('d1000000-0000-4000-8000-000000000002');
select public.admin_decide_business_trust_request(pg_temp.g('ver'),'APPROVE','Documentação legal conferida.');
select pg_temp.refused(format($$select public.admin_decide_business_trust_request(%L,'APPROVE','Documentação legal conferida.')$$,pg_temp.g('ver')),'TRUST_PAYMENT_REQUIRED');
select pg_temp.ok((select status='active' and expires_at between now()+interval '364 days' and now()+interval '366 days' from public.business_special_tags where business_id='d2000000-0000-4000-8000-000000000001' and tag_key='verified'),'approval grants the status with the configured validity');
select pg_temp.ok((select status='COMPLETED' from public.platform_service_orders where id=pg_temp.g('ord')),'service order is completed');

-- Public view: safe columns, no owner, no expired status.
select pg_temp.act('d1000000-0000-4000-8000-000000000001');
select public.admin_set_business_special_tag('d2000000-0000-4000-8000-000000000001','owner','active','Empresa do grupo proprietário');
select pg_temp.act(null);
set local role anon;
select pg_temp.ok((select array_agg(tag_key)=array['verified'] from public.business_special_tags where business_id='d2000000-0000-4000-8000-000000000001'),'owner is never public');
select pg_temp.refused($$select reason from public.business_special_tags$$,'permission denied');
reset role;
select pg_temp.act('d1000000-0000-4000-8000-000000000011');
set local role authenticated;
select pg_temp.ok((select count(*)=0 from public.business_special_tags where tag_key='owner'),'owner is hidden from company members too');
reset role;

-- Free configuration for partner, sponsor and owner.
select pg_temp.ok(public.business_configuration_is_free('d2000000-0000-4000-8000-000000000001'),'exempt company');
select pg_temp.refused($$select public.purchase_platform_service_with_credits('d3000000-0000-4000-8000-000000000004','d2000000-0000-4000-8000-000000000001',auth.uid(),gen_random_uuid())$$,'CONFIGURATION_IS_FREE');
select pg_temp.refused($$select public.create_mpesa_platform_service_order('d3000000-0000-4000-8000-000000000004','d2000000-0000-4000-8000-000000000001',auth.uid(),gen_random_uuid())$$,'CONFIGURATION_IS_FREE');
insert into v select 'free',public.request_free_configuration_service('d3000000-0000-4000-8000-000000000004','d2000000-0000-4000-8000-000000000001','Configurar o perfil completo.');
select pg_temp.ok(public.request_free_configuration_service('d3000000-0000-4000-8000-000000000004','d2000000-0000-4000-8000-000000000001','Configurar o perfil completo.')=pg_temp.g('free'),'repeated request is the same');
select pg_temp.ok((select fee_exempt and requested_price is null and status='ACCEPTED' from public.service_requests where id=pg_temp.g('free')) and pg_temp.balance('d2000000-0000-4000-8000-000000000001')=9400,'nothing is charged');
select pg_temp.refused($$select public.request_free_configuration_service('d3000000-0000-4000-8000-000000000005','d2000000-0000-4000-8000-000000000001','Serviço que não é de configuração.')$$,'CONFIGURATION_NOT_FREE');
select pg_temp.act('d1000000-0000-4000-8000-000000000012');
select pg_temp.refused($$select public.request_free_configuration_service('d3000000-0000-4000-8000-000000000004','d2000000-0000-4000-8000-000000000002','Empresa comum sem isenção.')$$,'CONFIGURATION_NOT_FREE');
select pg_temp.ok(public.purchase_platform_service_with_credits('d3000000-0000-4000-8000-000000000004','d2000000-0000-4000-8000-000000000002',auth.uid(),gen_random_uuid()) is not null,'ordinary companies still pay');
set local role authenticated;
select pg_temp.refused($$insert into public.service_requests(service_id,requester_user_id,status) values('d3000000-0000-4000-8000-000000000004',auth.uid(),'ACCEPTED')$$,'permission denied');
insert into public.service_requests(service_id,requester_user_id,requester_business_id,notes) values('d3000000-0000-4000-8000-000000000005',auth.uid(),'d2000000-0000-4000-8000-000000000002','Pedido normal');
reset role;

-- Certification: requires a certificate still valid; status follows its expiry.
insert into v select 'cert',public.create_business_trust_request('d2000000-0000-4000-8000-000000000002','CERTIFIED');
select pg_temp.pay(pg_temp.g('cert'));
select pg_temp.file('d2000000-0000-4000-8000-000000000002/legal.pdf'),pg_temp.file('d2000000-0000-4000-8000-000000000002/iso.pdf');
insert into v select 'legal',public.attach_business_trust_document(pg_temp.g('cert'),'d2000000-0000-4000-8000-000000000002/legal.pdf','legal.pdf');
select pg_temp.refused(format($$select public.submit_business_trust_request(%L,'Sem certificado por agora')$$,pg_temp.g('cert')),'CERTIFICATE_REQUIRED');
select pg_temp.refused(format($$select public.attach_business_trust_document(%L,'d2000000-0000-4000-8000-000000000002/iso.pdf','iso.pdf',null,'{"issuer":"SGS"}')$$,pg_temp.g('cert')),'INVALID_TRUST_DOCUMENT');
select public.attach_business_trust_document(pg_temp.g('cert'),'d2000000-0000-4000-8000-000000000002/iso.pdf','iso.pdf',
  (select id from public.business_trust_checklist_items where request_id=pg_temp.g('cert')),
  jsonb_build_object('issuer','Entidade X','reference','ISO-1','scope','Gestão da qualidade','issued_on',current_date-10,'expires_on',current_date+30));
select public.submit_business_trust_request(pg_temp.g('cert'));
select pg_temp.act('d1000000-0000-4000-8000-000000000004');
select public.admin_decide_business_trust_request(pg_temp.g('cert'),'APPROVE','Documentos e certificado conferidos.',current_date+400);
select pg_temp.ok((select expires_at<now()+interval '32 days' from public.business_special_tags where business_id='d2000000-0000-4000-8000-000000000002' and tag_key='certified'),'certified never outlives the certificate');
select pg_temp.ok((select count(*)=0 from public.business_special_tags where business_id='d2000000-0000-4000-8000-000000000002' and tag_key='verified'),'one status does not grant the other');

-- Dossier: one paid order per tender.
select pg_temp.act('d1000000-0000-4000-8000-000000000012');
insert into v select 'dos',public.create_business_trust_request('d2000000-0000-4000-8000-000000000002','DOSSIER',jsonb_build_object('title','Fornecimento de material','entity','Instituto Y','deadline',current_date+20,'scope','Organizar a proposta técnica e administrativa.'));
insert into v select 'dos2',public.create_business_trust_request('d2000000-0000-4000-8000-000000000002','DOSSIER',jsonb_build_object('title','Outro fornecimento','entity','Instituto Y','deadline',current_date+25,'scope','Organizar a proposta técnica e administrativa.'));
select pg_temp.ok(pg_temp.g('dos')<>pg_temp.g('dos2'),'each tender has its own request');
select pg_temp.pay(pg_temp.g('dos'));
select pg_temp.refused(format($$select public.purchase_platform_service_with_credits('d3000000-0000-4000-8000-000000000001','d2000000-0000-4000-8000-000000000002',auth.uid(),(select payment_key from public.business_trust_requests where id=%L))$$,pg_temp.g('dos2')),'TRUST_REQUEST_NOT_PAYABLE');
select pg_temp.ok(public.attach_business_trust_document(pg_temp.g('dos'),'d2000000-0000-4000-8000-000000000002/legal.pdf','legal.pdf') is not null,'archived documents can be reused');
select pg_temp.ok((select status='AWAITING_PAYMENT' from public.business_trust_requests where id=pg_temp.g('dos2')),'payment of one tender does not open another');
insert into v select 'reuse',id from public.business_trust_documents where request_id=pg_temp.g('dos');
select pg_temp.ok(public.remove_business_trust_document(pg_temp.g('reuse')) is null,'shared file survives removal');
select public.attach_business_trust_document(pg_temp.g('dos'),'d2000000-0000-4000-8000-000000000002/legal.pdf','legal.pdf');
select public.submit_business_trust_request(pg_temp.g('dos'));
select pg_temp.act('d1000000-0000-4000-8000-000000000002');
select public.admin_save_business_trust_item(pg_temp.g('dos'),null,'Proposta financeira',null);
select pg_temp.refused(format($$select public.admin_decide_business_trust_request(%L,'REVIEW','Pronto para revisão final')$$,pg_temp.g('dos')),'DELIVERABLE_REQUIRED');
select pg_temp.file('d2000000-0000-4000-8000-000000000002/entregas/dossier.pdf');
insert into v select 'out',public.attach_business_trust_document(pg_temp.g('dos'),'d2000000-0000-4000-8000-000000000002/entregas/dossier.pdf','dossier.pdf');
select public.admin_decide_business_trust_request(pg_temp.g('dos'),'REVIEW','Pronto para revisão final');
select pg_temp.act('d1000000-0000-4000-8000-000000000012');
set local role authenticated;
select pg_temp.ok((select count(*)=0 from public.business_trust_documents where deliverable) and (select count(*)=0 from storage.objects where name like '%/entregas/%'),'unfinished dossier is not visible to the company');
select pg_temp.refused(format($$select public.open_business_trust_document(%L)$$,pg_temp.g('out')),'FORBIDDEN');
reset role;
select pg_temp.act('d1000000-0000-4000-8000-000000000002');
select public.admin_decide_business_trust_request(pg_temp.g('dos'),'DELIVER','Dossier revisto e entregue.');
select pg_temp.act('d1000000-0000-4000-8000-000000000012');
set local role authenticated;
select pg_temp.ok((select count(*)=1 from public.business_trust_documents where deliverable) and (select count(*)=1 from storage.objects where name like '%/entregas/%'),'delivered dossier is available');
reset role;

-- Direct payment: pending opens nothing; confirmation does; a void allows a new attempt.
insert into v select 'mp',(public.create_mpesa_platform_service_order(r.service_id,r.business_id,auth.uid(),r.payment_key)->>'order_id')::uuid from public.business_trust_requests r where id=pg_temp.g('dos2');
select pg_temp.ok((select status='AWAITING_PAYMENT' and order_id=pg_temp.g('mp') from public.business_trust_requests where id=pg_temp.g('dos2')),'pending payment opens nothing');
insert into v select 'key',payment_key from public.business_trust_requests where id=pg_temp.g('dos2');
select pg_temp.act('d1000000-0000-4000-8000-000000000001');
select public.admin_cancel_platform_service_order(pg_temp.g('mp'),'Pagamento não concluído pelo cliente');
select pg_temp.ok((select status='AWAITING_PAYMENT' and order_id is null and payment_key<>pg_temp.g('key') from public.business_trust_requests where id=pg_temp.g('dos2')),'void frees the request with a new key');
select pg_temp.act('d1000000-0000-4000-8000-000000000012');
insert into v select 'mp2',(public.create_mpesa_platform_service_order(r.service_id,r.business_id,auth.uid(),r.payment_key)->>'order_id')::uuid from public.business_trust_requests r where id=pg_temp.g('dos2');
select pg_temp.act(null);
select public.confirm_mpesa_platform_service_payment('SERVICE:'||pg_temp.g('mp2'),'TX-TRUST-1',300,'MZN');
select pg_temp.ok((select status='DOCUMENTS_PENDING' from public.business_trust_requests where id=pg_temp.g('dos2')),'confirmed payment opens the dossier');
select pg_temp.act('d1000000-0000-4000-8000-000000000001');
select public.admin_cancel_platform_service_order(pg_temp.g('mp2'),'Devolução a pedido do cliente','DEV-TRUST-1');
select pg_temp.ok((select status='CANCELLED' from public.business_trust_requests where id=pg_temp.g('dos2')),'refund cancels the request');

-- Reviewers never decide on their own company; suspension and expiry take effect at once.
select pg_temp.act('d1000000-0000-4000-8000-000000000002');
insert into v select 'self',public.create_business_trust_request('d2000000-0000-4000-8000-000000000003','VERIFIED');
select pg_temp.pay(pg_temp.g('self'));
select pg_temp.file('d2000000-0000-4000-8000-000000000003/a.pdf');
select public.attach_business_trust_document(pg_temp.g('self'),'d2000000-0000-4000-8000-000000000003/a.pdf','a.pdf');
select public.submit_business_trust_request(pg_temp.g('self'),'Restantes documentos a caminho.');
select pg_temp.refused(format($$select public.admin_decide_business_trust_request(%L,'APPROVE','Aprovo a minha empresa')$$,pg_temp.g('self')),'SELF_REVIEW_NOT_ALLOWED');
select pg_temp.act('d1000000-0000-4000-8000-000000000001');
select public.admin_set_business_special_tag('d2000000-0000-4000-8000-000000000001','verified','suspended','Documento posto em causa');
select pg_temp.ok(not public.business_has_active_tag('d2000000-0000-4000-8000-000000000001',array['verified']),'suspension is immediate');
select public.admin_set_business_special_tag('d2000000-0000-4000-8000-000000000001','verified','active','Situação esclarecida');
select pg_temp.ok((select expires_at is not null from public.business_special_tags where business_id='d2000000-0000-4000-8000-000000000001' and tag_key='verified'),'reactivation keeps the approved validity');
update public.business_special_tags set expires_at=now()-interval '1 day' where tag_key='certified' and business_id='d2000000-0000-4000-8000-000000000002';
select pg_temp.act('d1000000-0000-4000-8000-000000000012');
select pg_temp.refused($$select public.create_business_trust_request('d2000000-0000-4000-8000-000000000002','DOSSIER','{}')$$,'TRUST_STATUS_REQUIRED');
select pg_temp.act('d1000000-0000-4000-8000-000000000004');
select pg_temp.ok((select revenue_mzn=300 and completed=1 from public.admin_business_trust_summary() where kind='DOSSIER'),'dossier revenue is separate');
select 'PASS: business trust, dossiers and free configuration' as result;
rollback;
