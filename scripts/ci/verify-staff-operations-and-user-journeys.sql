-- End-to-end checks for the staff operations, application, contact, catalogue, repository,
-- review and company media journeys. Runs in one transaction and leaves nothing behind.
begin;
create schema ci_journeys;

create function ci_journeys.act_as(p_user uuid) returns void language plpgsql as $$
begin
  perform set_config('role','none',true);
  perform set_config('request.jwt.claim.sub',coalesce(p_user::text,''),true);
  perform set_config('role',case when p_user is null then 'anon' else 'authenticated' end,true);
end $$;
create function ci_journeys.reset_actor() returns void language plpgsql as $$
begin perform set_config('role','none',true); perform set_config('request.jwt.claim.sub','',true); end $$;
-- Runs p_sql as p_user and requires it to be refused with a message containing p_expected.
create function ci_journeys.refused(p_user uuid,p_sql text,p_expected text,p_label text) returns void language plpgsql as $$
declare v_message text;
begin
  perform ci_journeys.act_as(p_user);
  begin
    execute p_sql;
  exception when others then v_message:=sqlerrm; end;
  perform ci_journeys.reset_actor();
  if v_message is null then raise exception 'NOT REFUSED: %',p_label; end if;
  if position(p_expected in v_message)=0 then raise exception 'WRONG REFUSAL: % -> %',p_label,v_message; end if;
end $$;
create function ci_journeys.expect(p_ok boolean,p_label text) returns void language plpgsql as $$
begin if p_ok is not true then raise exception 'FAILED: %',p_label; end if; end $$;
grant usage on schema ci_journeys to public;
grant execute on all functions in schema ci_journeys to public;

insert into auth.users(id,email) values
 ('c1000000-0000-4000-8000-000000000001','super@example.test'),
 ('c1000000-0000-4000-8000-000000000002','operacoes@example.test'),
 ('c1000000-0000-4000-8000-000000000003','conteudo@example.test'),
 ('c1000000-0000-4000-8000-000000000004','comercial@example.test'),
 ('c1000000-0000-4000-8000-000000000005','auditor@example.test'),
 ('c1000000-0000-4000-8000-000000000011','publicador@example.test'),
 ('c1000000-0000-4000-8000-000000000012','candidato@example.test'),
 ('c1000000-0000-4000-8000-000000000013','terceiro@example.test')
on conflict do nothing;
insert into public.profiles(id,full_name) select id,'Pessoa '||split_part(email,'@',1) from auth.users where id::text like 'c1000000-%'
on conflict(id) do update set full_name=excluded.full_name;
insert into public.platform_members(user_id,role,active) values
 ('c1000000-0000-4000-8000-000000000001','super_admin',true),
 ('c1000000-0000-4000-8000-000000000002','operations_manager',true),
 ('c1000000-0000-4000-8000-000000000003','content_manager',true),
 ('c1000000-0000-4000-8000-000000000004','commercial_manager',true),
 ('c1000000-0000-4000-8000-000000000005','auditor',true);
insert into public.businesses(id,owner_id,name,slug,is_public) values
 ('c2000000-0000-4000-8000-000000000001','c1000000-0000-4000-8000-000000000011','Vendedora Teste','vendedora-teste-ci',false),
 ('c2000000-0000-4000-8000-000000000002','c1000000-0000-4000-8000-000000000012','Candidata Teste','candidata-teste-ci',true);
insert into public.opportunities(id,owner_id,title,slug,type,status,description) values
 ('c3000000-0000-4000-8000-000000000001','c1000000-0000-4000-8000-000000000011','Programa de apoio','programa-ci','PROGRAM','PUBLISHED','Descrição de teste'),
 ('c3000000-0000-4000-8000-000000000002','c1000000-0000-4000-8000-000000000011','Rascunho','rascunho-ci','PROGRAM','DRAFT','Descrição de teste');

-- 1. Staff operate only what their role allows.
do $$
declare v_n integer;
begin
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000002');
  select count(*) into v_n from public.businesses where id='c2000000-0000-4000-8000-000000000001';
  perform ci_journeys.expect(v_n=1,'operations reads a private company');
  perform public.admin_set_business_visibility('c2000000-0000-4000-8000-000000000001',true,'Perfil verificado pela equipa');
  perform public.admin_archive_business('c2000000-0000-4000-8000-000000000001','Arquivo para verificação');
  perform public.admin_restore_business('c2000000-0000-4000-8000-000000000001','Restauro para verificação');
  perform public.admin_set_opportunity_status('c3000000-0000-4000-8000-000000000002','PUBLISHED','Conteúdo confirmado pela equipa');
  select count(*) into v_n from public.admin_list_business_audit('c2000000-0000-4000-8000-000000000001',10);
  perform ci_journeys.expect(v_n=3,'company audit records three decisions');
  select count(*) into v_n from public.admin_resolve_user_identities(array['c1000000-0000-4000-8000-000000000011'::uuid]) where email='publicador@example.test';
  perform ci_journeys.expect(v_n=1,'operations resolves the owner identity');
  perform ci_journeys.reset_actor();
  select count(*) into v_n from public.opportunities where id='c3000000-0000-4000-8000-000000000002' and status='PUBLISHED';
  perform ci_journeys.expect(v_n=1,'opportunity moderation is effective');
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000013');
  select count(*) into v_n from public.opportunity_applications;
  perform ci_journeys.expect(v_n=0,'ordinary account sees no applications');
  perform ci_journeys.reset_actor();
end $$;
select ci_journeys.refused('c1000000-0000-4000-8000-000000000003','select public.admin_archive_business(''c2000000-0000-4000-8000-000000000001'',''Tentativa sem permissão'')','FORBIDDEN','content manager archives a company');
select ci_journeys.refused('c1000000-0000-4000-8000-000000000005','select public.admin_set_opportunity_status(''c3000000-0000-4000-8000-000000000001'',''CLOSED'',''Tentativa do auditor'')','FORBIDDEN','auditor moderates');
select ci_journeys.refused('c1000000-0000-4000-8000-000000000002','select public.admin_transfer_business_ownership(''c2000000-0000-4000-8000-000000000001'',''c1000000-0000-4000-8000-000000000013'',''Tentativa de transferência'')','FORBIDDEN','operations transfers ownership');
select ci_journeys.refused('c1000000-0000-4000-8000-000000000013','select * from public.admin_resolve_user_identities(array[''c1000000-0000-4000-8000-000000000001''::uuid])','FORBIDDEN','ordinary account resolves identities');
select ci_journeys.refused('c1000000-0000-4000-8000-000000000013','select public.platform_member_has_permission(''c1000000-0000-4000-8000-000000000001'',''support.manage'')','permission denied','client probes another member');

-- 2. Support is assignable to authorised staff only.
insert into public.support_tickets(id,user_id,area,subject,status,priority) values
 ('c4000000-0000-4000-8000-000000000001','c1000000-0000-4000-8000-000000000013','Técnico','Ajuda com perfil','OPEN','NORMAL');
do $$
declare v_n integer;
begin
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000002');
  perform public.admin_set_support_ticket_assignee('c4000000-0000-4000-8000-000000000001','c1000000-0000-4000-8000-000000000002','Atribuição à operação');
  perform public.admin_set_support_ticket_priority('c4000000-0000-4000-8000-000000000001','HIGH','Impacto na conta');
  perform public.reply_to_support_ticket_as_staff('c4000000-0000-4000-8000-000000000001','Estamos a verificar.');
  perform public.admin_set_support_ticket_status('c4000000-0000-4000-8000-000000000001','RESOLVED','Pedido resolvido');
  perform public.admin_set_support_ticket_status('c4000000-0000-4000-8000-000000000001','OPEN','Utilizador voltou a contactar');
  select count(*) into v_n from public.admin_list_platform_staff();
  perform ci_journeys.expect(v_n>=5,'support sees the staff directory');
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000003');
  select count(*) into v_n from public.support_tickets;
  perform ci_journeys.expect(v_n=0,'content manager cannot read tickets');
  perform ci_journeys.reset_actor();
end $$;
select ci_journeys.refused('c1000000-0000-4000-8000-000000000002','select public.admin_set_support_ticket_assignee(''c4000000-0000-4000-8000-000000000001'',''c1000000-0000-4000-8000-000000000005'',''Atribuição inválida'')','SUPPORT_ASSIGNEE_NOT_AUTHORISED','ticket assigned to auditor');

-- 3. Applications: submit, receive, decide, notify, withdraw.
do $$
declare v_id uuid; v_n integer; v_row record;
begin
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000012');
  v_id:=(public.submit_opportunity_application('c3000000-0000-4000-8000-000000000001','c2000000-0000-4000-8000-000000000002','Temos interesse')->>'application_id')::uuid;
  perform ci_journeys.reset_actor();
  perform ci_journeys.expect(exists(select 1 from public.notifications where user_id='c1000000-0000-4000-8000-000000000011' and resource_type='OPPORTUNITY_RECEIVED_APPLICATION' and resource_id='c3000000-0000-4000-8000-000000000001'),'publisher is notified');
  perform ci_journeys.refused('c1000000-0000-4000-8000-000000000012',format('update public.opportunity_applications set status=''ACCEPTED'' where id=%L',v_id),'permission denied','applicant accepts self');
  perform ci_journeys.refused('c1000000-0000-4000-8000-000000000012',format('select public.decide_opportunity_application(%L,''ACCEPTED'',null)',v_id),'APPLICATION_NOT_FOUND','applicant decides');
  perform ci_journeys.refused('c1000000-0000-4000-8000-000000000002',format('select public.decide_opportunity_application(%L,''ACCEPTED'',null)',v_id),'APPLICATION_NOT_FOUND','staff decides for the publisher');
  perform ci_journeys.refused('c1000000-0000-4000-8000-000000000013','select * from public.list_received_opportunity_applications(''c3000000-0000-4000-8000-000000000001'')','OPPORTUNITY_FORBIDDEN','third party lists applications');
  perform ci_journeys.refused('c1000000-0000-4000-8000-000000000011',format('select public.decide_opportunity_application(%L,''REJECTED'',null)',v_id),'REJECTION_NOTE_REQUIRED','refusal without explanation');
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000011');
  select * into v_row from public.list_received_opportunity_applications('c3000000-0000-4000-8000-000000000001');
  perform ci_journeys.expect(v_row.applicant_email='candidato@example.test' and v_row.business_name='Candidata Teste','publisher sees who applied');
  perform public.decide_opportunity_application(v_id,'SHORTLISTED','Envie os documentos finais');
  perform ci_journeys.reset_actor();
  perform ci_journeys.expect(exists(select 1 from public.notifications where user_id='c1000000-0000-4000-8000-000000000012' and type='OPPORTUNITY_APPLICATION_STATUS' and body like '%pré-seleccionada%Envie os documentos finais%'),'applicant is notified with the note');
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000012');
  select * into v_row from public.list_my_opportunity_applications();
  perform ci_journeys.expect(v_row.status='SHORTLISTED' and v_row.last_note='Envie os documentos finais','applicant follows the decision');
  perform public.withdraw_opportunity_application(v_id);
  perform ci_journeys.reset_actor();
  select count(*) into v_n from public.opportunity_application_events where application_id=v_id;
  perform ci_journeys.expect(v_n=3,'application history is complete');
  perform ci_journeys.refused('c1000000-0000-4000-8000-000000000011',format('select public.decide_opportunity_application(%L,''ACCEPTED'',null)',v_id),'INVALID_APPLICATION_STATUS_TRANSITION','decision after withdrawal');
end $$;

-- 4. Contact messages reach support staff and nobody else.
insert into public.contact_messages(id,name,email,subject,message) values
 ('c5000000-0000-4000-8000-000000000001','Visitante','visitante@example.test','Publicidade','Quero anunciar no portal');
do $$
declare v_n integer;
begin
  select count(*) into v_n from public.notifications where type='CONTACT_MESSAGE' and resource_id='c5000000-0000-4000-8000-000000000001';
  perform ci_journeys.expect(v_n>=2,'support staff are alerted');
  perform ci_journeys.expect(not exists(select 1 from public.notifications where type='CONTACT_MESSAGE' and user_id='c1000000-0000-4000-8000-000000000005'),'auditor is not alerted');
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000002');
  perform public.admin_handle_contact_message('c5000000-0000-4000-8000-000000000001','STATUS_CHANGED','IN_PROGRESS',null);
  perform public.admin_handle_contact_message('c5000000-0000-4000-8000-000000000001','REPLIED','ANSWERED','Segue a nossa proposta.');
  select count(*) into v_n from public.contact_message_events where message_id='c5000000-0000-4000-8000-000000000001';
  perform ci_journeys.expect(v_n=2,'contact history is kept');
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000013');
  select count(*) into v_n from public.contact_messages;
  perform ci_journeys.expect(v_n=0,'ordinary account cannot read contacts');
  perform ci_journeys.reset_actor();
end $$;
select ci_journeys.refused(null,'select * from public.contact_messages','permission denied','anonymous reads contacts');
select ci_journeys.refused('c1000000-0000-4000-8000-000000000004','select public.admin_handle_contact_message(''c5000000-0000-4000-8000-000000000001'',''STATUS_CHANGED'',''ARCHIVED'',null)','FORBIDDEN','commercial handles contacts');

-- 5. Catalogue: only commercial staff, validated, audited, never by direct write.
do $$
declare v_service uuid; v_id uuid; v_n integer;
begin
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000004');
  v_service:=public.admin_save_catalogue_item('SERVICE',null,'{"code":"estudo-ci","name":"Estudo","description":"Estudo de mercado","category":"Inteligência","billing":"ONE_TIME","price":"1500"}','Novo serviço aprovado');
  perform public.admin_save_catalogue_item('SERVICE',v_service,'{"name":"Estudo","description":"Estudo de mercado","category":"Inteligência","billing":"ONE_TIME","price":"1800","active":false}','Revisão de preço aprovada');
  select count(*) into v_n from public.platform_services where id=v_service and price=1800 and not active and slug='estudo-ci';
  perform ci_journeys.expect(v_n=1,'commercial sees and edits a retired service');
  perform public.admin_save_catalogue_item('CREDIT_PACKAGE',null,'{"code":"CI100","name":"Pacote CI","credits":"100","price":"500"}','Pacote para verificação');
  v_id:=public.admin_save_catalogue_item('BUSINESS_AD',null,'{"code":"CI_AD","name":"Destaque CI","surface":"DIRECTORY","slot":"FEATURED","duration_days":"7","credits":"10","price":"100","capacity":"2"}','Formato para verificação');
  perform public.admin_save_catalogue_item('PARTNER_AD',null,'{"code":"CI_PAD","name":"Parceiro CI","description":"Formato","surface":"HOME","slot":"HERO","duration_days":"7","price":"100","capacity":"2"}','Formato para verificação');
  perform public.admin_save_catalogue_item('PLAN',null,'{"code":"CI_PLAN","name":"Plano CI","price":"0"}','Plano para verificação');
  select count(*) into v_n from public.platform_catalogue_audit_log where item_id=v_service and reason like '%aprovad%';
  perform ci_journeys.expect(v_n=2,'catalogue audit is complete');
  perform ci_journeys.reset_actor();
  perform ci_journeys.refused('c1000000-0000-4000-8000-000000000004',format('select public.admin_save_catalogue_item(''BUSINESS_AD'',%L,''{"name":"X1","surface":"HOME","slot":"HERO","duration_days":"7","credits":"10","price":"100","capacity":"2"}'',''Mudança de espaço'')',v_id),'AD_INVENTORY_IMMUTABLE','format moved to another place');
  perform ci_journeys.refused('c1000000-0000-4000-8000-000000000004',format('select public.admin_save_catalogue_item(''SERVICE'',%L,''{"name":"Estudo","description":"Estudo de mercado","category":"Inteligência","billing":"ONE_TIME","price":"-1"}'',''Preço negativo'')',v_service),'INVALID_CATALOGUE_PRICE','negative price');
  perform ci_journeys.refused('c1000000-0000-4000-8000-000000000005','update public.ad_products set direct_price_mzn=1','permission denied','auditor changes prices directly');
  perform ci_journeys.refused('c1000000-0000-4000-8000-000000000001','update public.platform_catalogue_audit_log set reason=''alterado agora''','permission denied','audit rewritten');
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000013');
  select count(*) into v_n from public.platform_services where id=v_service;
  perform ci_journeys.expect(v_n=0,'public does not see a retired service');
  perform ci_journeys.reset_actor();
end $$;
select ci_journeys.refused('c1000000-0000-4000-8000-000000000003','select public.admin_save_catalogue_item(''PLAN'',null,''{"code":"X1","name":"Plano","price":"1"}'',''Sem permissão'')','FORBIDDEN','content manager edits plans');

-- 6. Categories created by staff can classify an offer.
do $$
declare v_category uuid; v_n integer;
begin
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000002');
  v_category:=public.admin_save_catalogue_item('CATEGORY',null,'{"code":"categoria-ci","name":"Categoria CI"}','Categoria para verificação');
  perform ci_journeys.reset_actor();
  insert into public.listings(owner_id,business_id,title,slug,description,type,category_id)
  values('c1000000-0000-4000-8000-000000000011','c2000000-0000-4000-8000-000000000001','Oferta','oferta-ci','Descrição','PRODUCT',v_category);
  select count(*) into v_n from public.listings where category_id=v_category;
  perform ci_journeys.expect(v_n=1,'offer uses a directory category');
end $$;

-- 7. Repository.
do $$
declare v_item uuid; v_path text; v_n integer;
begin
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000003');
  v_item:=public.admin_save_repository_item(null,'Guia de Exportação','Texto','GUIDE',false,'Conteúdo em preparação');
  v_path:=v_item||'/guia.pdf';
  insert into storage.objects(bucket_id,name,metadata) values('repository-files',v_path,'{"mimetype":"application/pdf","size":2048}');
  perform public.admin_attach_repository_file(v_item,v_path,'guia.pdf');
  perform ci_journeys.act_as(null);
  select count(*) into v_n from public.repository_items where id=v_item;
  perform ci_journeys.expect(v_n=0,'draft content is private');
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000003');
  perform public.admin_save_repository_item(v_item,'Guia de Exportação','Texto','GUIDE',true,'Conteúdo aprovado');
  perform ci_journeys.act_as(null);
  select count(*) into v_n from public.repository_files where item_id=v_item and mime_type='application/pdf' and size_bytes=2048;
  perform ci_journeys.expect(v_n=1,'published content lists its file');
  select count(*) into v_n from public.repository_items where id=v_item and slug like 'guia-de-exportacao-%';
  perform ci_journeys.expect(v_n=1,'readable public address');
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000013');
  select count(*) into v_n from storage.objects where bucket_id='repository-files' and name=v_path;
  perform ci_journeys.expect(v_n=1,'member downloads the published file');
  perform ci_journeys.reset_actor();
end $$;
select ci_journeys.refused('c1000000-0000-4000-8000-000000000013','insert into public.repository_items(owner_id,title,slug,item_type,is_public) values(''c1000000-0000-4000-8000-000000000013'',''X'',''x-ci'',''GUIDE'',true)','permission denied','ordinary account publishes content');

-- 8. Reviews need an order the seller completed.
select set_config('request.jwt.claim.sub','c1000000-0000-4000-8000-000000000012',true),set_config('mozempresas.commerce_order_write','create',true);
insert into public.commerce_orders(id,buyer_user_id,status) values('c6000000-0000-4000-8000-000000000001','c1000000-0000-4000-8000-000000000012','COMPLETED');
insert into public.commerce_order_items(order_id,seller_business_id,title,type) values('c6000000-0000-4000-8000-000000000001','c2000000-0000-4000-8000-000000000001','Oferta','PRODUCT');
select ci_journeys.reset_actor();
select ci_journeys.refused('c1000000-0000-4000-8000-000000000012','select public.submit_business_review(''c6000000-0000-4000-8000-000000000001'',''c2000000-0000-4000-8000-000000000001'',5,null)','REVIEW_REQUIRES_COMPLETED_ORDER','completion not recorded by the seller');
insert into public.commerce_order_events(order_id,actor_user_id,event_type,from_status,to_status) values('c6000000-0000-4000-8000-000000000001','c1000000-0000-4000-8000-000000000011','STATUS_CHANGED','AGREED','COMPLETED');
do $$
declare v_id uuid; v_n integer;
begin
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000012');
  v_id:=public.submit_business_review('c6000000-0000-4000-8000-000000000001','c2000000-0000-4000-8000-000000000001',5,'Bom serviço');
  perform public.submit_business_review('c6000000-0000-4000-8000-000000000001','c2000000-0000-4000-8000-000000000001',4,'Bom serviço, com atraso');
  perform ci_journeys.act_as(null);
  select count(*) into v_n from public.reviews where resource_id='c2000000-0000-4000-8000-000000000001' and rating=4;
  perform ci_journeys.expect(v_n=1,'one public review per buyer, corrected in place');
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000003');
  perform public.admin_set_review_visibility(v_id,true,'Linguagem inadequada');
  perform ci_journeys.act_as(null);
  select count(*) into v_n from public.reviews where id=v_id;
  perform ci_journeys.expect(v_n=0,'hidden review leaves the public page');
  perform ci_journeys.reset_actor();
end $$;
select ci_journeys.refused(null,'select author_id from public.reviews','permission denied','anonymous reads review authors');
select ci_journeys.refused('c1000000-0000-4000-8000-000000000013','insert into public.reviews(author_id,resource_type,resource_id,rating) values(''c1000000-0000-4000-8000-000000000013'',''BUSINESS'',''c2000000-0000-4000-8000-000000000001'',1)','permission denied','review without purchase');
select ci_journeys.refused('c1000000-0000-4000-8000-000000000011','select public.submit_business_review(''c6000000-0000-4000-8000-000000000001'',''c2000000-0000-4000-8000-000000000001'',5,null)','REVIEW_OWN_BUSINESS_FORBIDDEN','owner reviews own company');

-- 9. Company images stay inside the uploader's folder.
do $$
begin
  perform ci_journeys.act_as('c1000000-0000-4000-8000-000000000011');
  insert into storage.objects(bucket_id,name) values('business-media','c1000000-0000-4000-8000-000000000011/logo.png');
  perform ci_journeys.reset_actor();
end $$;
select ci_journeys.refused('c1000000-0000-4000-8000-000000000013','insert into storage.objects(bucket_id,name) values(''business-media'',''c1000000-0000-4000-8000-000000000011/logo2.png'')','row-level security','upload into another account folder');

rollback;
\echo 'PASS: staff operations and user journeys'
