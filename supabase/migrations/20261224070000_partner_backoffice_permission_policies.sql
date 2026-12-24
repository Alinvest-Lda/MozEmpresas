-- Delegate institutional partner backoffice table access to explicit platform permissions.
-- Approval and financial settlement permissions remain separate from relationship management.

drop policy if exists partner_accounts_admin_manage_f326 on public.partner_accounts;
create policy partner_accounts_admin_manage_f326
  on public.partner_accounts for all to authenticated
  using (public.has_platform_permission('partners.manage'))
  with check (public.has_platform_permission('partners.manage'));

drop policy if exists partner_contacts_admin_all on public.partner_contacts;
create policy partner_contacts_admin_all
  on public.partner_contacts for all to authenticated
  using (public.has_platform_permission('partners.manage'))
  with check (public.has_platform_permission('partners.manage'));

drop policy if exists partner_contracts_admin_all on public.partner_contracts;
create policy partner_contracts_admin_all
  on public.partner_contracts for all to authenticated
  using (public.has_platform_permission('partners.contracts.manage'))
  with check (public.has_platform_permission('partners.contracts.manage'));

drop policy if exists partner_engagements_admin_all on public.partner_service_engagements;
create policy partner_engagements_admin_all
  on public.partner_service_engagements for all to authenticated
  using (public.has_platform_permission('partners.manage'))
  with check (public.has_platform_permission('partners.manage'));

drop policy if exists partner_reports_admin_all on public.partner_report_deliveries;
create policy partner_reports_admin_all
  on public.partner_report_deliveries for all to authenticated
  using (public.has_platform_permission('partners.reports.manage'))
  with check (public.has_platform_permission('partners.reports.manage'));

drop policy if exists partner_admin_manage_financial_documents_f326 on public.financial_documents;
create policy partner_admin_manage_financial_documents_f326
  on public.financial_documents for all to authenticated
  using (public.has_platform_permission('commercial.manage'))
  with check (public.has_platform_permission('commercial.manage'));

drop policy if exists partner_admin_manage_financial_payments_f326 on public.financial_payments;
create policy partner_admin_manage_financial_payments_f326
  on public.financial_payments for all to authenticated
  using (public.has_platform_permission('commercial.manage'))
  with check (public.has_platform_permission('commercial.manage'));


-- Partner relationship edits are delegated to the scoped partner manager permission.
create or replace function public.admin_update_partner_account(
 p_account_id uuid,p_name text,p_legal_name text,p_tax_id text,p_billing_address text,p_billing_city text,
 p_contact_email text,p_contact_phone text,p_operating_model text,p_status text,
 p_description text,p_internal_notes text,p_reason text
) returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
declare v_account public.partner_accounts;
begin
 if auth.uid() is null or not public.has_platform_permission('partners.manage') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
 if p_account_id is null or length(trim(coalesce(p_name,''))) not between 2 and 180 or length(trim(coalesce(p_reason,''))) not between 8 and 500 then raise exception 'INVALID_PARTNER_ACCOUNT' using errcode='22023'; end if;
 if p_operating_model not in ('MANAGED','STRATEGIC') or p_status not in ('ACTIVE','SUSPENDED','CLOSED') then raise exception 'INVALID_PARTNER_STATE' using errcode='22023'; end if;
 perform set_config('app.partner_change_reason',trim(p_reason),true);
 update public.partner_accounts set name=trim(p_name),legal_name=nullif(trim(coalesce(p_legal_name,'')),''),tax_id=nullif(trim(coalesce(p_tax_id,'')),''),
 billing_address=nullif(trim(coalesce(p_billing_address,'')),''),billing_city=nullif(trim(coalesce(p_billing_city,'')),''),
 contact_email=nullif(trim(coalesce(p_contact_email,'')),''),contact_phone=nullif(trim(coalesce(p_contact_phone,'')),''),
 operating_model=p_operating_model,status=p_status,
 description=nullif(trim(coalesce(p_description,'')),''),internal_notes=nullif(trim(coalesce(p_internal_notes,'')),'')
 where id=p_account_id returning * into v_account;
 if not found then raise exception 'PARTNER_ACCOUNT_NOT_FOUND' using errcode='P0002'; end if;
 return jsonb_build_object('id',v_account.id,'status',v_account.status);
end $$;
revoke all on function public.admin_update_partner_account(uuid,text,text,text,text,text,text,text,text,text,text,text,text) from public,anon;
grant execute on function public.admin_update_partner_account(uuid,text,text,text,text,text,text,text,text,text,text,text,text) to authenticated;

create or replace function public.admin_update_partner_contact(
 p_contact_id uuid,p_full_name text,p_role_title text,p_email text,p_phone text,p_is_primary boolean,
 p_is_billing_contact boolean,p_receives_reports boolean,p_active boolean,p_reason text
) returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
declare v_account_id uuid;
begin
 if auth.uid() is null or not public.has_platform_permission('partners.manage') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
 if p_contact_id is null or length(trim(coalesce(p_full_name,''))) not between 2 and 160 or (nullif(trim(coalesce(p_email,'')),'') is null and nullif(trim(coalesce(p_phone,'')),'') is null) or length(trim(coalesce(p_reason,''))) not between 8 and 500 then raise exception 'INVALID_PARTNER_CONTACT' using errcode='22023'; end if;
 perform set_config('app.partner_change_reason',trim(p_reason),true);
 select account_id into v_account_id from public.partner_contacts where id=p_contact_id for update;
 if not found then raise exception 'PARTNER_CONTACT_NOT_FOUND' using errcode='P0002'; end if;
 if p_is_primary then update public.partner_contacts set is_primary=false where account_id=v_account_id and is_primary and id<>p_contact_id; end if;
 update public.partner_contacts set full_name=trim(p_full_name),role_title=nullif(trim(coalesce(p_role_title,'')),''),
 email=nullif(trim(coalesce(p_email,'')),''),phone=nullif(trim(coalesce(p_phone,'')),''),
 is_primary=p_is_primary,is_billing_contact=p_is_billing_contact,receives_reports=p_receives_reports,
 active=p_active,updated_at=now() where id=p_contact_id;
 return jsonb_build_object('id',p_contact_id,'account_id',v_account_id);
end $$;
revoke all on function public.admin_update_partner_contact(uuid,text,text,text,text,boolean,boolean,boolean,boolean,text) from public,anon;
grant execute on function public.admin_update_partner_contact(uuid,text,text,text,text,boolean,boolean,boolean,boolean,text) to authenticated;


-- Remove the retired self-service/hybrid operating modes. Existing institutional
-- records are normalised to internal management without deleting relationship data.
update public.partner_accounts
set operating_model='MANAGED'
where operating_model in ('SELF_SERVICE','HYBRID');
alter table public.partner_accounts
  drop constraint if exists partner_accounts_operating_model_check;
alter table public.partner_accounts
  add constraint partner_accounts_operating_model_check
  check (operating_model in ('MANAGED','STRATEGIC'));

-- Partner managers may register ordinary institutional benefits. Exclusivity
-- activation remains reserved to the approval permission (Super Admin).
drop policy if exists partner_entitlements_backoffice_read on public.partner_entitlements;
create policy partner_entitlements_backoffice_read
  on public.partner_entitlements for select to authenticated
  using (public.has_platform_permission('partners.view'));
drop policy if exists partner_entitlements_backoffice_insert on public.partner_entitlements;
create policy partner_entitlements_backoffice_insert
  on public.partner_entitlements for insert to authenticated
  with check (
    public.has_platform_permission('partners.exclusivity.approve')
    or (
      entitlement_type <> 'EXCLUSIVITY'
      and public.has_platform_permission('partners.exclusivity.manage')
    )
  );

-- Backoffice campaign creation is distinct from campaign moderation and activation.
drop policy if exists partner_campaigns_backoffice_insert on public.partner_ad_campaigns;
create policy partner_campaigns_backoffice_insert
  on public.partner_ad_campaigns for insert to authenticated
  with check (public.has_platform_permission('partners.campaigns.manage'));

-- Internal partner document vault: scoped staff access, immutable document versions,
-- and no return of the retired partner-user storage access.
drop policy if exists partner_documents_staff_read on public.partner_documents;
create policy partner_documents_staff_read
  on public.partner_documents for select to authenticated
  using (public.has_platform_permission('partners.view'));
drop policy if exists partner_documents_staff_insert on public.partner_documents;
create policy partner_documents_staff_insert
  on public.partner_documents for insert to authenticated
  with check (
    public.has_platform_permission('partners.manage')
    and uploaded_by=(select auth.uid())
  );

create or replace function public.guard_partner_document_insert()
returns trigger language plpgsql security invoker
set search_path=pg_catalog,public,auth,storage,pg_temp as $$
declare v_account uuid; v_series text; v_previous public.partner_documents;
begin
 if auth.uid() is null or not public.has_platform_permission('partners.manage') then
  raise exception 'FORBIDDEN' using errcode='42501';
 end if;
 if new.uploaded_by is distinct from auth.uid() then raise exception 'DOCUMENT_ACTOR_MISMATCH' using errcode='42501'; end if;
 if new.storage_path not like new.account_id::text||'/%' then raise exception 'DOCUMENT_PATH_ACCOUNT_MISMATCH' using errcode='23514'; end if;
 if not exists(select 1 from storage.objects o where o.bucket_id='partner-documents' and o.name=new.storage_path) then raise exception 'DOCUMENT_OBJECT_NOT_FOUND' using errcode='23503'; end if;
 if new.parent_type='CONTRACT' then select account_id into v_account from public.partner_contracts where id=new.parent_id;
 elsif new.parent_type='ENGAGEMENT' then select account_id into v_account from public.partner_service_engagements where id=new.parent_id;
 elsif new.parent_type='REPORT' then select account_id into v_account from public.partner_report_deliveries where id=new.parent_id;
 elsif new.parent_type='CAMPAIGN' then select account_id into v_account from public.partner_ad_campaigns where id=new.parent_id;
 else v_account:=new.account_id;
 end if;
 if v_account is distinct from new.account_id then raise exception 'DOCUMENT_PARENT_ACCOUNT_MISMATCH' using errcode='23514'; end if;
 if new.document_type='SIGNED_CONTRACT' and new.parent_type<>'CONTRACT' then raise exception 'SIGNED_CONTRACT_REQUIRES_CONTRACT' using errcode='23514'; end if;
 v_series:=case when new.parent_type='GENERAL' then 'GENERAL' else new.parent_type||':'||new.parent_id::text end;
 perform pg_advisory_xact_lock(hashtextextended(new.account_id::text||':'||new.document_type||':'||v_series,0));
 select * into v_previous from public.partner_documents
 where account_id=new.account_id and document_type=new.document_type and series_key=v_series
 order by version_number desc limit 1;
 new.series_key:=v_series;
 new.version_number:=coalesce(v_previous.version_number,0)+1;
 new.previous_version_id:=v_previous.id;
 return new;
end $$;
revoke all on function public.guard_partner_document_insert() from public,anon,authenticated;

drop policy if exists partner_documents_storage_staff_read on storage.objects;
create policy partner_documents_storage_staff_read on storage.objects for select to authenticated
 using(bucket_id='partner-documents' and public.has_platform_permission('partners.view'));
drop policy if exists partner_documents_storage_staff_upload on storage.objects;
create policy partner_documents_storage_staff_upload on storage.objects for insert to authenticated
 with check (
  bucket_id='partner-documents'
  and public.has_platform_permission('partners.manage')
  and (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
 );

-- Contact creation is an operational action, not an administrator-governance action.
create or replace function public.admin_create_partner_contact_f376(
  p_account_id uuid,p_full_name text,p_role_title text,p_email text,p_phone text,
  p_is_primary boolean,p_is_billing_contact boolean,p_receives_reports boolean
) returns uuid language plpgsql security invoker
set search_path=pg_catalog,public,auth,pg_temp as $$
declare v_actor uuid:=auth.uid(); v_contact_id uuid; v_account_status text;
begin
 if v_actor is null or not public.has_platform_permission('partners.manage') then
  raise exception 'FORBIDDEN' using errcode='42501';
 end if;
 if p_account_id is null
   or length(trim(coalesce(p_full_name,''))) not between 2 and 160
   or (nullif(trim(coalesce(p_email,'')),'') is null and nullif(trim(coalesce(p_phone,'')),'') is null) then
  raise exception 'INVALID_PARTNER_CONTACT' using errcode='22023';
 end if;
 select status into v_account_status from public.partner_accounts where id=p_account_id for update;
 if not found or v_account_status is distinct from 'ACTIVE' then
  raise exception 'PARTNER_ACCOUNT_NOT_ACTIVE' using errcode='23514';
 end if;
 perform set_config('app.partner_change_reason','Contacto institucional criado através do backoffice',true);
 if coalesce(p_is_primary,false) then
  update public.partner_contacts set is_primary=false,updated_at=now()
  where account_id=p_account_id and active=true and is_primary=true;
 end if;
 insert into public.partner_contacts(
  account_id,full_name,role_title,email,phone,is_primary,is_billing_contact,receives_reports,active,created_by
 ) values (
  p_account_id,trim(p_full_name),nullif(trim(coalesce(p_role_title,'')),''),
  nullif(lower(trim(coalesce(p_email,''))),''),nullif(trim(coalesce(p_phone,'')),''),
  coalesce(p_is_primary,false),coalesce(p_is_billing_contact,false),
  coalesce(p_receives_reports,true),true,v_actor
 ) returning id into v_contact_id;
 return v_contact_id;
end $$;
revoke all on function public.admin_create_partner_contact_f376(uuid,text,text,text,text,boolean,boolean,boolean) from public,anon;
grant execute on function public.admin_create_partner_contact_f376(uuid,text,text,text,text,boolean,boolean,boolean) to authenticated;


-- Preserve immutable audit capture when a Partnerships Manager uploads a document.
create or replace function public.audit_partner_document_insert()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,auth,pg_temp as $$
begin
 insert into public.partner_operational_audit(
  account_id,entity_type,entity_id,action,actor_user_id,before_state,after_state,reason
 ) values (
  new.account_id,'DOCUMENT',new.id,'DOCUMENT_UPLOADED',new.uploaded_by,null,
  jsonb_build_object(
   'document_type',new.document_type,'parent_type',new.parent_type,
   'parent_id',new.parent_id,'title',new.title,'version_number',new.version_number,
   'storage_path',new.storage_path,'sha256_hash',new.sha256_hash
  ),
  'Documento institucional carregado e versão registada'
 );
 return new;
end $$;
revoke all on function public.audit_partner_document_insert() from public,anon,authenticated;
drop trigger if exists partner_documents_version_guard on public.partner_documents;
create trigger partner_documents_version_guard before insert on public.partner_documents
for each row execute function public.guard_partner_document_insert();
drop trigger if exists partner_documents_audit_insert on public.partner_documents;
create trigger partner_documents_audit_insert after insert on public.partner_documents
for each row execute function public.audit_partner_document_insert();


-- The retired portal flag is permanently fail-closed, including direct table updates.
create or replace function public.guard_partner_account_lifecycle()
returns trigger language plpgsql set search_path=pg_catalog,public,pg_temp as $$
begin
 if tg_op='UPDATE' and old.status='CLOSED' and new.status<>'CLOSED' then
  raise exception 'PARTNER_ACCOUNT_CLOSED_TERMINAL' using errcode='23514';
 end if;
 new.updated_at:=now();
 return new;
end $$;
revoke all on function public.guard_partner_account_lifecycle() from public,anon,authenticated;
drop trigger if exists partner_accounts_lifecycle_guard on public.partner_accounts;
create trigger partner_accounts_lifecycle_guard before insert or update on public.partner_accounts
for each row execute function public.guard_partner_account_lifecycle();
-- Remove the obsolete RPC signature and the portal-only database attribute.
drop function if exists public.admin_update_partner_account(uuid,text,text,text,text,text,text,text,text,text,boolean,text,text,text);
alter table public.partner_accounts drop column if exists portal_enabled;
