-- Notification delivery must not roll back the business operation that
-- generated it. Preserve the primary audit/state mutation and record technical
-- delivery failures separately for Super Admin review.

create or replace function public.notify_business_governance_owner()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_business_name text;
begin
  begin
    select b.name into v_business_name from public.businesses b where b.id = new.business_id;

    if new.action = 'OWNERSHIP_TRANSFERRED' then
      if new.old_owner_id is not null and new.old_owner_id is distinct from new.new_owner_id
        and exists(select 1 from public.profiles p where p.id=new.old_owner_id) then
        insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
        values(new.old_owner_id,'BUSINESS_GOVERNANCE','Titularidade da empresa actualizada',
          'A titularidade de "'||left(coalesce(v_business_name,'a empresa'),120)||'" foi transferida para outro titular. Se precisar de esclarecimentos, contacte o suporte.',
          'BUSINESS',new.business_id);
      end if;
      if new.new_owner_id is not null and exists(select 1 from public.profiles p where p.id=new.new_owner_id) then
        insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
        values(new.new_owner_id,'BUSINESS_GOVERNANCE','Empresa atribuída à sua conta',
          'A empresa "'||left(coalesce(v_business_name,'empresa'),120)||'" foi associada à sua conta como titular. Consulte o seu painel para confirmar os dados.',
          'BUSINESS',new.business_id);
      end if;
    elsif new.action in ('VISIBILITY_CHANGED','BUSINESS_ARCHIVED','BUSINESS_RESTORED')
      and new.new_owner_id is not null
      and exists(select 1 from public.profiles p where p.id=new.new_owner_id) then
      insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
      values(new.new_owner_id,'BUSINESS_GOVERNANCE',
        case new.action when 'VISIBILITY_CHANGED' then 'Visibilidade da empresa actualizada' when 'BUSINESS_ARCHIVED' then 'Empresa arquivada' else 'Empresa restaurada' end,
        case new.action
          when 'VISIBILITY_CHANGED' then 'A visibilidade pública de "'||left(coalesce(v_business_name,'a empresa'),120)||'" foi alterada pela administração.'
          when 'BUSINESS_ARCHIVED' then 'A empresa "'||left(coalesce(v_business_name,'a empresa'),120)||'" foi arquivada pela administração e deixou de estar visível no directório.'
          else 'A empresa "'||left(coalesce(v_business_name,'a empresa'),120)||'" foi restaurada pela administração. A visibilidade pública deverá ser confirmada separadamente.'
        end,'BUSINESS',new.business_id);
    end if;
  exception when others then
    perform public.record_notification_delivery_failure('business-governance','notify_business_governance_owner','BUSINESS',new.business_id,SQLSTATE);
  end;
  return new;
end;
$function$;

create or replace function public.capture_service_request_status_event_f372()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_service_name text;
begin
  if new.status is not distinct from old.status then return new; end if;

  insert into public.service_request_status_events(service_request_id,actor_user_id,from_status,to_status)
  values(new.id,auth.uid(),old.status,new.status);

  if new.requester_user_id is not null and new.requester_user_id is distinct from auth.uid() then
    select name into v_service_name from public.platform_services where id=new.service_id;
    begin
      insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
      values(new.requester_user_id,'SERVICE_REQUEST_UPDATED','Pedido de serviço actualizado',
        'O pedido de '||coalesce(v_service_name,'serviço')||' passou para o estado '||lower(replace(new.status,'_',' '))||'.',
        'SERVICE_REQUEST',new.id);
    exception when others then
      perform public.record_notification_delivery_failure('services','capture_service_request_status_event_f372','SERVICE_REQUEST',new.id,SQLSTATE);
    end;
  end if;
  return new;
end;
$function$;

create or replace function public.notify_support_message_recipient()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_ticket_user uuid;
  v_assigned_to uuid;
  v_subject text;
  v_assignee_active boolean := false;
begin
  select t.user_id,t.assigned_to,t.subject into v_ticket_user,v_assigned_to,v_subject
  from public.support_tickets t where t.id=new.ticket_id;
  if v_ticket_user is null then return new; end if;

  begin
    if new.sender_role='BACKOFFICE' then
      if v_ticket_user is distinct from new.sender_user_id then
        insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
        values(v_ticket_user,'SUPPORT','Nova resposta do backoffice',
          'O backoffice respondeu ao atendimento "'||left(coalesce(v_subject,'Suporte'),120)||'". '||left(new.body,180),
          'SUPPORT_TICKET',new.ticket_id);
      end if;
    elsif new.sender_role='USER' then
      if v_assigned_to is not null then
        select exists(select 1 from public.platform_members pm where pm.user_id=v_assigned_to and pm.active=true and pm.role='super_admin')
        into v_assignee_active;
      end if;
      if v_assignee_active and v_assigned_to is distinct from new.sender_user_id then
        insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
        values(v_assigned_to,'SUPPORT','Nova mensagem num atendimento atribuído',
          'O utilizador respondeu ao atendimento "'||left(coalesce(v_subject,'Suporte'),120)||'". '||left(new.body,180),
          'SUPPORT_TICKET',new.ticket_id);
      else
        insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
        select pm.user_id,'SUPPORT','Novo atendimento ou resposta por tratar',
          'Existe uma nova mensagem no atendimento "'||left(coalesce(v_subject,'Suporte'),120)||'". '||left(new.body,180),
          'SUPPORT_TICKET',new.ticket_id
        from public.platform_members pm
        where pm.active=true and pm.role='super_admin'
          and pm.user_id is distinct from new.sender_user_id
          and pm.user_id is distinct from v_ticket_user;
      end if;
    end if;
  exception when others then
    perform public.record_notification_delivery_failure('support','notify_support_message_recipient','SUPPORT_TICKET',new.ticket_id,SQLSTATE);
  end;
  return new;
end;
$function$;

create or replace function public.notify_business_and_partner_lifecycle_change()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_new jsonb:=to_jsonb(new);
  v_old jsonb:=to_jsonb(old);
  v_status text:=v_new->>'status';
  v_old_status text:=v_old->>'status';
  v_recipient uuid;
  v_account uuid;
  v_title text;
  v_body text;
  v_resource text;
  v_entity uuid:=(v_new->>'id')::uuid;
  v_label text;
begin
  if tg_op<>'UPDATE' or v_status is not distinct from v_old_status then return new; end if;
  v_label:=case tg_table_name
    when 'credit_purchase_requests' then 'pedido de compra de créditos'
    when 'platform_service_orders' then 'ordem de serviço'
    when 'service_requests' then 'pedido de serviço'
    when 'partner_ad_campaigns' then 'campanha publicitária'
    when 'partner_ad_payment_orders' then 'cobrança de campanha'
    else 'operação' end;

  if tg_table_name in ('partner_ad_campaigns','partner_ad_payment_orders') then
    v_account:=nullif(v_new->>'account_id','')::uuid;
    v_resource:=case when tg_table_name='partner_ad_campaigns' then 'PARTNER_AD_CAMPAIGN' else 'PARTNER_AD_PAYMENT_ORDER' end;
    select m.user_id into v_recipient from public.partner_account_members m
    join public.partner_accounts a on a.id=m.account_id join public.profiles p on p.id=m.user_id
    where m.account_id=v_account and m.active=true and a.status='ACTIVE' and a.portal_enabled=true
      and p.account_status='ACTIVE' and p.user_type='parceiro' limit 1;
  else
    v_recipient:=nullif(v_new->>'requester_user_id','')::uuid;
    v_resource:=case tg_table_name when 'credit_purchase_requests' then 'CREDIT_PURCHASE_REQUEST'
      when 'platform_service_orders' then 'PLATFORM_SERVICE_ORDER' else 'SERVICE_REQUEST' end;
  end if;
  if v_recipient is null or v_recipient is not distinct from auth.uid() then return new; end if;

  v_title:=case v_status
    when 'PAID' then 'Pagamento confirmado' when 'COMPLETED' then 'Serviço concluído'
    when 'FAILED' then 'Operação não concluída' when 'REJECTED' then 'Pedido não aprovado'
    when 'CANCELLED' then 'Operação cancelada' when 'PROCESSING' then 'Pedido em processamento'
    when 'APPROVED' then 'Pedido aprovado' when 'ACTIVE' then 'Campanha activada'
    when 'PAUSED' then 'Campanha pausada' when 'ENDED' then 'Campanha terminada'
    when 'REFUNDED' then 'Pagamento reembolsado' else 'Actualização de pedido' end;
  v_body:='O estado do seu '||v_label||' foi actualizado de "'||coalesce(v_old_status,'—')||'" para "'||coalesce(v_status,'—')||'".';

  begin
    insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
    values(v_recipient,'BUSINESS_LIFECYCLE',v_title,v_body,v_resource,v_entity);
  exception when others then
    perform public.record_notification_delivery_failure('business-lifecycle','notify_business_and_partner_lifecycle_change',v_resource,v_entity,SQLSTATE);
  end;
  return new;
end;
$function$;
