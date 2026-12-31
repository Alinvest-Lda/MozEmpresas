-- Open the day-to-day backoffice (directory, listings, opportunities, support) to the
-- internal roles that already hold the matching permission. Ownership transfer, staff,
-- user accounts, payment configuration and financial settlement remain super_admin only.

-- 1. Support operations: previously no granular permission existed for them.
insert into public.platform_role_permissions(role,permission) values
  ('system_admin','support.manage'),
  ('operations_manager','support.manage')
on conflict (role,permission) do nothing;

-- Internal helper for triggers and assignee checks: evaluates another member's permission.
-- Not callable by clients; clients only ever evaluate themselves via has_platform_permission.
create or replace function public.platform_member_has_permission(p_user_id uuid,p_permission text)
returns boolean
language sql stable security definer
set search_path=pg_catalog,public,pg_temp
as $function$
  select exists(
    select 1 from public.platform_members pm
    where pm.user_id=p_user_id and pm.active=true
      and (pm.role='super_admin' or exists(
        select 1 from public.platform_role_permissions rp
        where rp.role=pm.role and rp.permission=p_permission))
  );
$function$;
revoke all on function public.platform_member_has_permission(uuid,text) from public,anon,authenticated;

-- 2. Read boundaries. Mutations stay behind the audited RPCs below.
drop policy if exists "platform staff read businesses" on public.businesses;
create policy "platform staff read businesses" on public.businesses for select to authenticated
using ((select public.has_platform_permission('businesses.view')));

drop policy if exists "platform staff read listings" on public.listings;
create policy "platform staff read listings" on public.listings for select to authenticated
using ((select public.has_platform_permission('listings.view')));

drop policy if exists "platform staff read listing moderation" on public.listing_moderation_events;
create policy "platform staff read listing moderation" on public.listing_moderation_events for select to authenticated
using ((select public.has_platform_permission('listings.view')));

drop policy if exists "platform staff read opportunities" on public.opportunities;
create policy "platform staff read opportunities" on public.opportunities for select to authenticated
using ((select public.has_platform_permission('opportunities.view')));

drop policy if exists "platform staff read opportunity events" on public.opportunity_events;
create policy "platform staff read opportunity events" on public.opportunity_events for select to authenticated
using ((select public.has_platform_permission('opportunities.view')));

drop policy if exists "platform staff read support tickets" on public.support_tickets;
create policy "platform staff read support tickets" on public.support_tickets for select to authenticated
using ((select public.has_platform_permission('support.manage')));

drop policy if exists "platform staff read support messages" on public.support_messages;
create policy "platform staff read support messages" on public.support_messages for select to authenticated
using ((select public.has_platform_permission('support.manage')));

drop policy if exists "platform staff read support events" on public.support_ticket_events;
create policy "platform staff read support events" on public.support_ticket_events for select to authenticated
using ((select public.has_platform_permission('support.manage')));

-- 3. Names and emails of the people behind the records staff are handling. Profiles are
-- private by RLS, so the screens had been falling back to raw identifiers.
create or replace function public.admin_resolve_user_identities(p_user_ids uuid[])
returns table(user_id uuid,full_name text,email text)
language plpgsql stable security definer
set search_path=pg_catalog,public,auth,pg_temp
as $function$
begin
  if auth.uid() is null or not (
    public.has_platform_permission('businesses.view')
    or public.has_platform_permission('opportunities.view')
    or public.has_platform_permission('support.manage')
  ) then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  if coalesce(cardinality(p_user_ids),0)>200 then
    raise exception 'TOO_MANY_IDENTITIES' using errcode='22023';
  end if;
  return query
  select u.id,coalesce(nullif(btrim(p.full_name),''),split_part(u.email::text,'@',1)),u.email::text
  from auth.users u left join public.profiles p on p.id=u.id
  where u.id=any(coalesce(p_user_ids,'{}'::uuid[]));
end;
$function$;
revoke all on function public.admin_resolve_user_identities(uuid[]) from public,anon;
grant execute on function public.admin_resolve_user_identities(uuid[]) to authenticated;

-- 4. Same audited routines as before, now gated by the specific permission.

create or replace function public.admin_set_business_visibility(p_business_id uuid,p_is_public boolean,p_reason text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
declare v_actor uuid:=auth.uid(); v_business public.businesses; v_reason text:=nullif(trim(coalesce(p_reason,'')),'');
begin
 if v_actor is null or not public.has_platform_permission('businesses.manage') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
 if p_business_id is null or p_is_public is null or length(coalesce(v_reason,''))<8 or length(v_reason)>500 then raise exception 'INVALID_VISIBILITY_CHANGE' using errcode='22023'; end if;
 select * into v_business from public.businesses where id=p_business_id for update;
 if not found then raise exception 'BUSINESS_NOT_FOUND' using errcode='P0002'; end if;
 if v_business.archived_at is not null then raise exception 'BUSINESS_ARCHIVED' using errcode='23514'; end if;
 if v_business.is_public=p_is_public then raise exception 'VISIBILITY_UNCHANGED' using errcode='23514'; end if;
 update public.businesses set is_public=p_is_public,updated_at=now() where id=p_business_id;
 insert into public.business_admin_audit_log(business_id,actor_user_id,action,old_owner_id,new_owner_id,old_is_public,new_is_public,old_archived_at,new_archived_at,reason)
 values(p_business_id,v_actor,'VISIBILITY_CHANGED',v_business.owner_id,v_business.owner_id,v_business.is_public,p_is_public,v_business.archived_at,v_business.archived_at,v_reason);
 return jsonb_build_object('business_id',p_business_id,'is_public',p_is_public);
end $$;
revoke all on function public.admin_set_business_visibility(uuid,boolean,text) from public,anon;
grant execute on function public.admin_set_business_visibility(uuid,boolean,text) to authenticated;

create or replace function public.admin_archive_business(p_business_id uuid,p_reason text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
declare v_actor uuid:=auth.uid(); v_business public.businesses; v_reason text:=nullif(trim(coalesce(p_reason,'')),''); v_now timestamptz:=now();
begin
 if v_actor is null or not public.has_platform_permission('businesses.manage') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
 if p_business_id is null or length(coalesce(v_reason,''))<8 or length(v_reason)>500 then raise exception 'INVALID_ARCHIVE' using errcode='22023'; end if;
 select * into v_business from public.businesses where id=p_business_id for update;
 if not found then raise exception 'BUSINESS_NOT_FOUND' using errcode='P0002'; end if;
 if v_business.archived_at is not null then raise exception 'BUSINESS_ALREADY_ARCHIVED' using errcode='23514'; end if;
 update public.businesses set archived_at=v_now,is_public=false,updated_at=v_now where id=p_business_id;
 insert into public.business_admin_audit_log(business_id,actor_user_id,action,old_owner_id,new_owner_id,old_is_public,new_is_public,old_archived_at,new_archived_at,reason)
 values(p_business_id,v_actor,'BUSINESS_ARCHIVED',v_business.owner_id,v_business.owner_id,v_business.is_public,false,null,v_now,v_reason);
 return jsonb_build_object('business_id',p_business_id,'archived_at',v_now);
end $$;
revoke all on function public.admin_archive_business(uuid,text) from public,anon;
grant execute on function public.admin_archive_business(uuid,text) to authenticated;

create or replace function public.admin_restore_business(p_business_id uuid,p_reason text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp as $$
declare v_actor uuid:=auth.uid(); v_business public.businesses; v_reason text:=nullif(trim(coalesce(p_reason,'')),'');
begin
 if v_actor is null or not public.has_platform_permission('businesses.manage') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
 if p_business_id is null or length(coalesce(v_reason,''))<8 or length(v_reason)>500 then raise exception 'INVALID_RESTORE' using errcode='22023'; end if;
 select * into v_business from public.businesses where id=p_business_id for update;
 if not found then raise exception 'BUSINESS_NOT_FOUND' using errcode='P0002'; end if;
 if v_business.archived_at is null then raise exception 'BUSINESS_NOT_ARCHIVED' using errcode='23514'; end if;
 update public.businesses set archived_at=null,is_public=false,updated_at=now() where id=p_business_id;
 insert into public.business_admin_audit_log(business_id,actor_user_id,action,old_owner_id,new_owner_id,old_is_public,new_is_public,old_archived_at,new_archived_at,reason)
 values(p_business_id,v_actor,'BUSINESS_RESTORED',v_business.owner_id,v_business.owner_id,v_business.is_public,false,v_business.archived_at,null,v_reason);
 return jsonb_build_object('business_id',p_business_id,'archived_at',null);
end $$;
revoke all on function public.admin_restore_business(uuid,text) from public,anon;
grant execute on function public.admin_restore_business(uuid,text) to authenticated;

create or replace function public.admin_list_business_audit(p_business_id uuid default null,p_limit integer default 100)
returns table(id uuid,business_id uuid,business_name text,actor_user_id uuid,action text,old_owner_id uuid,new_owner_id uuid,old_is_public boolean,new_is_public boolean,old_archived_at timestamptz,new_archived_at timestamptz,reason text,metadata jsonb,created_at timestamptz)
language plpgsql stable security definer set search_path=pg_catalog,public,auth,pg_temp as $$
begin
 if auth.uid() is null or not public.has_platform_permission('businesses.view') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
 return query select a.id,a.business_id,b.name,a.actor_user_id,a.action,a.old_owner_id,a.new_owner_id,a.old_is_public,a.new_is_public,a.old_archived_at,a.new_archived_at,a.reason,a.metadata,a.created_at
 from public.business_admin_audit_log a join public.businesses b on b.id=a.business_id
 where p_business_id is null or a.business_id=p_business_id
 order by a.created_at desc limit greatest(1,least(coalesce(p_limit,100),200));
end $$;
revoke all on function public.admin_list_business_audit(uuid,integer) from public,anon;
grant execute on function public.admin_list_business_audit(uuid,integer) to authenticated;

create or replace function public.admin_set_listing_status(
  p_listing_id uuid, p_new_status public.listing_status, p_reason text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare v_listing public.listings; v_allowed boolean := false;
begin
  if auth.uid() is null or not public.has_platform_permission('listings.manage') then raise exception 'FORBIDDEN'; end if;
  if p_listing_id is null or p_new_status is null or length(trim(coalesce(p_reason,''))) < 8 or length(trim(p_reason)) > 500 then
    raise exception 'INVALID_LISTING_MODERATION';
  end if;
  select * into v_listing from public.listings where id=p_listing_id for update;
  if not found then raise exception 'LISTING_NOT_FOUND'; end if;
  v_allowed := case v_listing.status::text
    when 'DRAFT' then p_new_status::text in ('PUBLISHED','ARCHIVED')
    when 'PUBLISHED' then p_new_status::text in ('PAUSED','SOLD_OUT','ARCHIVED')
    when 'PAUSED' then p_new_status::text in ('PUBLISHED','SOLD_OUT','ARCHIVED')
    when 'SOLD_OUT' then p_new_status::text in ('PUBLISHED','ARCHIVED')
    when 'ARCHIVED' then false
    else false
  end;
  if not v_allowed then raise exception 'INVALID_LISTING_STATUS_TRANSITION'; end if;
  perform set_config('app.listing_moderation_reason',trim(p_reason),true);
  update public.listings set status=p_new_status,updated_at=now() where id=p_listing_id;
end;
$function$;
revoke all on function public.admin_set_listing_status(uuid,public.listing_status,text) from public,anon;
grant execute on function public.admin_set_listing_status(uuid,public.listing_status,text) to authenticated;

-- The status column is an enum: the previous text assignment failed at run time.
create or replace function public.admin_set_opportunity_status(
  p_opportunity_id uuid, p_new_status text, p_reason text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare v_opportunity public.opportunities; v_allowed boolean := false;
begin
  if auth.uid() is null or not public.has_platform_permission('opportunities.manage') then raise exception 'FORBIDDEN'; end if;
  if p_opportunity_id is null or p_new_status not in ('DRAFT','PUBLISHED','CLOSED','ARCHIVED')
    or length(trim(coalesce(p_reason,''))) < 8 or length(trim(p_reason)) > 500 then
    raise exception 'INVALID_OPPORTUNITY_MODERATION';
  end if;
  select * into v_opportunity from public.opportunities where id=p_opportunity_id for update;
  if not found then raise exception 'OPPORTUNITY_NOT_FOUND'; end if;
  v_allowed := case v_opportunity.status::text
    when 'DRAFT' then p_new_status='PUBLISHED'
    when 'PUBLISHED' then p_new_status in ('CLOSED','ARCHIVED')
    when 'CLOSED' then p_new_status in ('PUBLISHED','ARCHIVED')
    when 'ARCHIVED' then p_new_status='DRAFT'
    else false
  end;
  if not v_allowed then raise exception 'INVALID_OPPORTUNITY_STATUS_TRANSITION'; end if;
  perform set_config('app.opportunity_moderation_reason',trim(p_reason),true);
  update public.opportunities set status=p_new_status::public.opportunity_status,updated_at=now() where id=p_opportunity_id;
end;
$function$;
revoke all on function public.admin_set_opportunity_status(uuid,text,text) from public,anon;
grant execute on function public.admin_set_opportunity_status(uuid,text,text) to authenticated;

-- Transitions now match guard_support_ticket_status_transition and the screen (RESOLVED could
-- not be reopened, and two listed moves were always refused by the guard).
create or replace function public.admin_set_support_ticket_status(
  p_ticket_id uuid, p_status text, p_reason text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare v_old text; v_allowed boolean := false;
begin
  if auth.uid() is null or not public.has_platform_permission('support.manage') then raise exception 'FORBIDDEN'; end if;
  if p_ticket_id is null or length(trim(coalesce(p_reason,''))) < 8 or length(trim(p_reason)) > 500 then
    raise exception 'INVALID_REASON_OR_TICKET';
  end if;
  select status into v_old from public.support_tickets where id=p_ticket_id for update;
  if not found then raise exception 'SUPPORT_TICKET_NOT_FOUND'; end if;
  v_allowed := case v_old
    when 'OPEN' then p_status in ('IN_PROGRESS','WAITING_USER','RESOLVED','CLOSED')
    when 'IN_PROGRESS' then p_status in ('WAITING_USER','RESOLVED','CLOSED')
    when 'WAITING_USER' then p_status in ('IN_PROGRESS','RESOLVED','CLOSED')
    when 'RESOLVED' then p_status in ('OPEN','CLOSED')
    when 'CLOSED' then false
    else false
  end;
  if not v_allowed then raise exception 'INVALID_SUPPORT_STATUS_TRANSITION'; end if;
  perform set_config('app.support_action_reason',trim(p_reason),true);
  update public.support_tickets
  set status=p_status,closed_at=case when p_status='CLOSED' then now() else null end,updated_at=now()
  where id=p_ticket_id;
end;
$function$;
revoke all on function public.admin_set_support_ticket_status(uuid,text,text) from public,anon;
grant execute on function public.admin_set_support_ticket_status(uuid,text,text) to authenticated;

create or replace function public.admin_set_support_ticket_assignee(
  p_ticket_id uuid, p_assignee_id uuid, p_reason text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare v_old uuid;
begin
  if auth.uid() is null or not public.has_platform_permission('support.manage') then raise exception 'FORBIDDEN'; end if;
  if p_ticket_id is null or length(trim(coalesce(p_reason,''))) < 8 or length(trim(p_reason)) > 500 then
    raise exception 'INVALID_REASON_OR_TICKET';
  end if;
  if p_assignee_id is not null and not public.platform_member_has_permission(p_assignee_id,'support.manage') then
    raise exception 'SUPPORT_ASSIGNEE_NOT_AUTHORISED' using errcode='23514';
  end if;
  select assigned_to into v_old from public.support_tickets where id=p_ticket_id for update;
  if not found then raise exception 'SUPPORT_TICKET_NOT_FOUND'; end if;
  if v_old is not distinct from p_assignee_id then raise exception 'SUPPORT_ASSIGNMENT_UNCHANGED'; end if;
  perform set_config('app.support_action_reason',trim(p_reason),true);
  update public.support_tickets set assigned_to=p_assignee_id,updated_at=now() where id=p_ticket_id;
end;
$function$;
revoke all on function public.admin_set_support_ticket_assignee(uuid,uuid,text) from public,anon;
grant execute on function public.admin_set_support_ticket_assignee(uuid,uuid,text) to authenticated;

create or replace function public.admin_set_support_ticket_priority(
  p_ticket_id uuid,
  p_priority text,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_old_priority text;
begin
  if auth.uid() is null or not public.has_platform_permission('support.manage') then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
  if p_ticket_id is null or p_priority is null
    or p_priority not in ('LOW','NORMAL','MEDIUM','HIGH','URGENT')
    or length(trim(coalesce(p_reason,''))) < 8
    or length(trim(p_reason)) > 500 then
    raise exception 'INVALID_SUPPORT_PRIORITY';
  end if;

  select priority into v_old_priority
  from public.support_tickets
  where id = p_ticket_id
  for update;
  if not found then raise exception 'SUPPORT_TICKET_NOT_FOUND' using errcode = 'P0002'; end if;
  if v_old_priority is not distinct from p_priority then
    raise exception 'SUPPORT_PRIORITY_UNCHANGED' using errcode = '23514';
  end if;

  perform set_config('app.support_action_reason',trim(p_reason),true);
  update public.support_tickets
  set priority = p_priority,
      updated_at = now()
  where id = p_ticket_id;
end;
$function$;
revoke all on function public.admin_set_support_ticket_priority(uuid,text,text) from public,anon;
grant execute on function public.admin_set_support_ticket_priority(uuid,text,text) to authenticated;

create or replace function public.reply_to_support_ticket_as_staff(p_ticket_id uuid,p_body text)
returns uuid language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare v_actor uuid:=auth.uid(); v_status text; v_message_id uuid;
begin
 if v_actor is null or not public.has_platform_permission('support.manage') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
 if p_ticket_id is null or length(btrim(coalesce(p_body,''))) not between 1 and 5000 then raise exception 'INVALID_SUPPORT_REPLY' using errcode='22023'; end if;
 select t.status into v_status from public.support_tickets t where t.id=p_ticket_id for update;
 if not found then raise exception 'SUPPORT_TICKET_NOT_FOUND' using errcode='P0002'; end if;
 if v_status in ('CLOSED','RESOLVED') then raise exception 'SUPPORT_TICKET_NOT_REPLYABLE' using errcode='23514'; end if;
 update public.support_tickets set status='WAITING_USER',updated_at=now() where id=p_ticket_id;
 insert into public.support_messages(ticket_id,sender_user_id,sender_role,body) values(p_ticket_id,v_actor,'BACKOFFICE',btrim(p_body)) returning id into v_message_id; return v_message_id;
end $$;
revoke all on function public.reply_to_support_ticket_as_staff(uuid,text) from public,anon;
grant execute on function public.reply_to_support_ticket_as_staff(uuid,text) to authenticated;

create or replace function public.admin_list_platform_staff()
returns table(user_id uuid,full_name text,role text,active boolean)
language plpgsql stable security definer set search_path=public,auth as $$
begin
 if auth.uid() is null or not public.has_platform_permission('support.manage') then raise exception 'FORBIDDEN'; end if;
 return query
 select pm.user_id,coalesce(nullif(trim(p.full_name),''),split_part(u.email,'@',1)) as full_name,pm.role,pm.active
 from public.platform_members pm
 left join public.profiles p on p.id=pm.user_id
 left join auth.users u on u.id=pm.user_id
 where pm.active=true order by pm.role,full_name;
end; $$;
revoke all on function public.admin_list_platform_staff() from public,anon;
grant execute on function public.admin_list_platform_staff() to authenticated;

-- Restoring still requires the audited routine; the guard now accepts the same permission.
create or replace function public.guard_business_archive_restore_b8_t13()
returns trigger
language plpgsql
set search_path = pg_catalog, public, auth, pg_temp
as $function$
declare
  v_actor uuid := auth.uid();
  v_can_restore boolean := v_actor is not null and public.has_platform_permission('businesses.manage');
begin
  if old.archived_at is not null and new.archived_at is null
     and not (current_user = 'postgres' and v_can_restore) then
    raise exception 'BUSINESS_RESTORE_REQUIRES_ADMIN_WORKFLOW' using errcode = '42501';
  end if;
  return new;
end;
$function$;
revoke all on function public.guard_business_archive_restore_b8_t13() from public,anon,authenticated;
drop trigger if exists guard_business_archive_restore_b8_t13 on public.businesses;
create trigger guard_business_archive_restore_b8_t13 before update of archived_at on public.businesses
for each row execute function public.guard_business_archive_restore_b8_t13();

create or replace function public.guard_support_ticket_assignee()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  if new.assigned_to is not distinct from old.assigned_to then
    return new;
  end if;

  if new.assigned_to is not null and not public.platform_member_has_permission(new.assigned_to,'support.manage') then
    raise exception 'SUPPORT_ASSIGNEE_NOT_AUTHORISED'
      using errcode = '23514';
  end if;

  return new;
end;
$function$;
revoke all on function public.guard_support_ticket_assignee() from public,anon,authenticated;
drop trigger if exists guard_support_ticket_assignee_trigger on public.support_tickets;
create trigger guard_support_ticket_assignee_trigger before update of assigned_to on public.support_tickets
for each row execute function public.guard_support_ticket_assignee();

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
        v_assignee_active := public.platform_member_has_permission(v_assigned_to,'support.manage');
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
        where public.platform_member_has_permission(pm.user_id,'support.manage')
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
revoke all on function public.notify_support_message_recipient() from public,anon,authenticated;
