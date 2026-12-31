-- Close two journeys that ended nowhere after the external partner portal was retired:
-- (1) publishers could be notified of an application but never read or decide it;
-- (2) public contact messages were stored with no reader, owner or state.

-- ---------------------------------------------------------------------------
-- 1. Opportunity applications
-- ---------------------------------------------------------------------------
alter table public.opportunity_application_events add column if not exists note text;

-- The publisher reads applications to their own opportunities; staff with opportunity
-- oversight can read them for support and moderation, but not decide them.
drop policy if exists "opportunity owners read received applications" on public.opportunity_applications;
create policy "opportunity owners read received applications"
on public.opportunity_applications for select to authenticated
using (
  status<>'DRAFT' and exists(
    select 1 from public.opportunities o
    where o.id=opportunity_applications.opportunity_id and o.owner_id=(select auth.uid())
  )
);
drop policy if exists "platform staff read opportunity applications" on public.opportunity_applications;
create policy "platform staff read opportunity applications"
on public.opportunity_applications for select to authenticated
using (status<>'DRAFT' and (select public.has_platform_permission('opportunities.view')));

drop policy if exists "platform staff read opportunity application events" on public.opportunity_application_events;
create policy "platform staff read opportunity application events"
on public.opportunity_application_events for select to authenticated
using ((select public.has_platform_permission('opportunities.view')));

-- All status changes go through the RPCs below, so none can skip the note and history.
revoke update on public.opportunity_applications from anon,authenticated;
revoke update(status,updated_at) on public.opportunity_applications from anon,authenticated;

-- An applicant may withdraw until a final decision exists.
create or replace function public.guard_opportunity_application_status_transition()
returns trigger language plpgsql set search_path=pg_catalog,public,pg_temp
as $function$
begin
  if new.status is distinct from old.status and not (
    (old.status='DRAFT' and new.status in ('SUBMITTED','WITHDRAWN'))
    or (old.status='SUBMITTED' and new.status in ('UNDER_REVIEW','SHORTLISTED','ACCEPTED','REJECTED','WITHDRAWN'))
    or (old.status='UNDER_REVIEW' and new.status in ('SHORTLISTED','ACCEPTED','REJECTED','WITHDRAWN'))
    or (old.status='SHORTLISTED' and new.status in ('ACCEPTED','REJECTED','WITHDRAWN'))
  ) then
    raise exception 'INVALID_APPLICATION_STATUS_TRANSITION:%->%',old.status,new.status using errcode='23514';
  end if;
  return new;
end;
$function$;
revoke all on function public.guard_opportunity_application_status_transition() from public,anon,authenticated;
drop trigger if exists guard_opportunity_application_status_transition_trigger on public.opportunity_applications;
create trigger guard_opportunity_application_status_transition_trigger before update of status on public.opportunity_applications
for each row execute function public.guard_opportunity_application_status_transition();

create or replace function public.capture_opportunity_application_event()
returns trigger language plpgsql security definer set search_path=pg_catalog,public,pg_temp
as $function$
declare
  v_title text;
  v_owner uuid;
  v_actor uuid:=auth.uid();
  v_note text:=nullif(btrim(coalesce(current_setting('app.application_status_note',true),'')),'');
  v_label text;
begin
  if tg_op='INSERT' then
    insert into public.opportunity_application_events(application_id,actor_user_id,event_type,new_status)
    values(new.id,v_actor,'SUBMITTED',new.status);
    return new;
  end if;
  if new.status is not distinct from old.status then return new; end if;

  insert into public.opportunity_application_events(application_id,actor_user_id,event_type,old_status,new_status,note)
  values(new.id,v_actor,'STATUS_CHANGED',old.status,new.status,v_note);

  select o.title,o.owner_id into v_title,v_owner from public.opportunities o where o.id=new.opportunity_id;
  v_title:=left(coalesce(v_title,'oportunidade'),120);
  begin
    if new.status='WITHDRAWN' then
      if v_owner is not null and v_owner is distinct from v_actor then
        insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
        values(v_owner,'OPPORTUNITY_APPLICATION','Candidatura retirada',
          'Um candidato retirou a sua candidatura à oportunidade "'||v_title||'".',
          'OPPORTUNITY_RECEIVED_APPLICATION',new.opportunity_id);
      end if;
    elsif new.applicant_user_id is not null and new.applicant_user_id is distinct from v_actor then
      v_label:=case new.status
        when 'UNDER_REVIEW' then 'em análise' when 'SHORTLISTED' then 'pré-seleccionada'
        when 'ACCEPTED' then 'aceite' when 'REJECTED' then 'não seleccionada' else lower(new.status) end;
      insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
      values(new.applicant_user_id,'OPPORTUNITY_APPLICATION_STATUS','Actualização da sua candidatura',
        'A sua candidatura à oportunidade "'||v_title||'" está agora: '||v_label||'.'
          ||case when v_note is null then '' else ' Mensagem da entidade: '||left(v_note,300) end,
        'OPPORTUNITY_APPLICATION',new.id);
    end if;
  exception when others then
    perform public.record_notification_delivery_failure('opportunities','capture_opportunity_application_event','OPPORTUNITY_APPLICATION',new.id,SQLSTATE);
  end;
  return new;
end;
$function$;
revoke all on function public.capture_opportunity_application_event() from public,anon,authenticated;

-- Point the publisher's notification at the received applications, not at the public page.
create or replace function public.notify_opportunity_application_owner()
returns trigger language plpgsql security definer set search_path=pg_catalog,public,pg_temp
as $function$
declare v_owner uuid; v_title text;
begin
  select o.owner_id,o.title into v_owner,v_title from public.opportunities o where o.id=new.opportunity_id;
  if v_owner is null or v_owner=new.applicant_user_id then return new; end if;
  begin
    insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
    values(v_owner,'OPPORTUNITY_APPLICATION','Nova resposta a uma oportunidade',
      'Foi submetida uma candidatura à oportunidade "'||left(coalesce(v_title,'oportunidade'),120)||'".',
      'OPPORTUNITY_RECEIVED_APPLICATION',new.opportunity_id);
  exception when others then
    perform public.record_notification_delivery_failure('opportunities','notify_opportunity_application_owner','OPPORTUNITY',new.opportunity_id,SQLSTATE);
  end;
  return new;
end;
$function$;
revoke all on function public.notify_opportunity_application_owner() from public,anon,authenticated;
drop trigger if exists notify_opportunity_application_owner_trigger on public.opportunity_applications;
create trigger notify_opportunity_application_owner_trigger after insert on public.opportunity_applications
for each row execute function public.notify_opportunity_application_owner();

create or replace function public.decide_opportunity_application(
  p_application_id uuid,p_new_status text,p_note text default null
) returns jsonb
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare
  v_actor uuid:=auth.uid();
  v_application public.opportunity_applications%rowtype;
  v_note text:=nullif(btrim(coalesce(p_note,'')),'');
begin
  if v_actor is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
  if p_application_id is null or p_new_status is null
    or p_new_status not in ('UNDER_REVIEW','SHORTLISTED','ACCEPTED','REJECTED')
    or length(coalesce(v_note,''))>1000 then
    raise exception 'INVALID_APPLICATION_DECISION' using errcode='22023';
  end if;
  -- A refusal must be explained to the applicant.
  if p_new_status='REJECTED' and length(coalesce(v_note,''))<8 then
    raise exception 'REJECTION_NOTE_REQUIRED' using errcode='22023';
  end if;
  select a.* into v_application
  from public.opportunity_applications a
  join public.opportunities o on o.id=a.opportunity_id
  where a.id=p_application_id and o.owner_id=v_actor
  for update of a;
  if not found then raise exception 'APPLICATION_NOT_FOUND' using errcode='42501'; end if;
  if v_application.status=p_new_status then raise exception 'APPLICATION_STATUS_UNCHANGED' using errcode='23514'; end if;

  perform set_config('app.application_status_note',coalesce(v_note,''),true);
  update public.opportunity_applications set status=p_new_status,updated_at=now() where id=p_application_id;
  perform set_config('app.application_status_note','',true);
  return jsonb_build_object('id',p_application_id,'old_status',v_application.status,'new_status',p_new_status);
end;
$function$;
revoke all on function public.decide_opportunity_application(uuid,text,text) from public,anon;
grant execute on function public.decide_opportunity_application(uuid,text,text) to authenticated;

create or replace function public.withdraw_opportunity_application(p_application_id uuid)
returns void
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_actor uuid:=auth.uid(); v_status text;
begin
  if v_actor is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
  select status into v_status from public.opportunity_applications
  where id=p_application_id and applicant_user_id=v_actor for update;
  if not found then raise exception 'APPLICATION_NOT_FOUND' using errcode='42501'; end if;
  if v_status not in ('DRAFT','SUBMITTED','UNDER_REVIEW','SHORTLISTED') then
    raise exception 'APPLICATION_NOT_WITHDRAWABLE' using errcode='23514';
  end if;
  update public.opportunity_applications set status='WITHDRAWN',updated_at=now() where id=p_application_id;
end;
$function$;
revoke all on function public.withdraw_opportunity_application(uuid) from public,anon;
grant execute on function public.withdraw_opportunity_application(uuid) to authenticated;

-- Applicant identity and contact, disclosed only to the publisher they applied to.
create or replace function public.list_received_opportunity_applications(p_opportunity_id uuid)
returns table(
  application_id uuid,status text,cover_note text,submitted_at timestamptz,updated_at timestamptz,
  applicant_name text,applicant_email text,business_name text,business_slug text,business_phone text,business_email text
)
language plpgsql stable security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
begin
  if auth.uid() is null or not exists(
    select 1 from public.opportunities o where o.id=p_opportunity_id and o.owner_id=auth.uid()
  ) then raise exception 'OPPORTUNITY_FORBIDDEN' using errcode='42501'; end if;
  return query
  select a.id,a.status,a.cover_note,coalesce(a.submitted_at,a.created_at),a.updated_at,
    coalesce(nullif(btrim(p.full_name),''),'Candidato'),u.email::text,b.name,
    case when b.is_public and b.archived_at is null then b.slug end,b.phone,b.email
  from public.opportunity_applications a
  left join public.profiles p on p.id=a.applicant_user_id
  left join auth.users u on u.id=a.applicant_user_id
  left join public.businesses b on b.id=a.applicant_business_id
  where a.opportunity_id=p_opportunity_id and a.status not in ('DRAFT','WITHDRAWN')
  order by coalesce(a.submitted_at,a.created_at) desc
  limit 500;
end;
$function$;
revoke all on function public.list_received_opportunity_applications(uuid) from public,anon;
grant execute on function public.list_received_opportunity_applications(uuid) to authenticated;

-- An applicant keeps seeing the title of an opportunity after it closes.
create or replace function public.list_my_opportunity_applications()
returns table(
  application_id uuid,status text,cover_note text,submitted_at timestamptz,updated_at timestamptz,
  business_name text,opportunity_title text,opportunity_slug text,opportunity_status text,
  organization text,closes_at timestamptz,last_note text
)
language plpgsql stable security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
begin
  if auth.uid() is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
  return query
  select a.id,a.status,a.cover_note,coalesce(a.submitted_at,a.created_at),a.updated_at,b.name,
    o.title,o.slug,o.status::text,o.organization,o.closes_at,
    (select e.note from public.opportunity_application_events e
      where e.application_id=a.id and e.new_status=a.status order by e.created_at desc limit 1)
  from public.opportunity_applications a
  join public.opportunities o on o.id=a.opportunity_id
  left join public.businesses b on b.id=a.applicant_business_id
  where a.applicant_user_id=auth.uid()
  order by a.updated_at desc limit 200;
end;
$function$;
revoke all on function public.list_my_opportunity_applications() from public,anon;
grant execute on function public.list_my_opportunity_applications() to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Contact inbox
-- ---------------------------------------------------------------------------
alter table public.contact_messages
  add column if not exists status text not null default 'NEW',
  add column if not exists assigned_to uuid references auth.users(id) on delete set null,
  add column if not exists updated_at timestamptz not null default now();
alter table public.contact_messages drop constraint if exists contact_messages_status_check;
alter table public.contact_messages add constraint contact_messages_status_check
  check(status in ('NEW','IN_PROGRESS','ANSWERED','ARCHIVED'));
create index if not exists contact_messages_status_created_idx on public.contact_messages(status,created_at desc);
create index if not exists contact_messages_assigned_to_idx on public.contact_messages(assigned_to) where assigned_to is not null;

create table if not exists public.contact_message_events(
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.contact_messages(id) on delete cascade,
  actor_user_id uuid references auth.users(id) on delete set null,
  event_type text not null check(event_type in ('STATUS_CHANGED','NOTE','REPLIED')),
  old_status text,
  new_status text not null,
  body text,
  created_at timestamptz not null default now()
);
create index if not exists contact_message_events_message_idx on public.contact_message_events(message_id,created_at desc);
create index if not exists contact_message_events_actor_idx on public.contact_message_events(actor_user_id);

alter table public.contact_messages enable row level security;
alter table public.contact_message_events enable row level security;
revoke all on public.contact_messages,public.contact_message_events from anon,authenticated;
grant select on public.contact_messages,public.contact_message_events to authenticated;
grant select,insert on public.contact_messages to service_role;
revoke update,delete,truncate on public.contact_message_events from service_role;
drop policy if exists "support staff read contact messages" on public.contact_messages;
create policy "support staff read contact messages" on public.contact_messages for select to authenticated
using ((select public.has_platform_permission('support.manage')));
drop policy if exists "support staff read contact events" on public.contact_message_events;
create policy "support staff read contact events" on public.contact_message_events for select to authenticated
using ((select public.has_platform_permission('support.manage')));

-- p_event_type REPLIED records a reply that has already left by email.
create or replace function public.admin_handle_contact_message(
  p_message_id uuid,p_event_type text,p_new_status text,p_body text default null
) returns void
language plpgsql security definer set search_path=pg_catalog,public,auth,pg_temp
as $function$
declare v_actor uuid:=auth.uid(); v_old text; v_body text:=nullif(btrim(coalesce(p_body,'')),'');
begin
  if v_actor is null or not public.has_platform_permission('support.manage') then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;
  if p_message_id is null or p_event_type is null or p_event_type not in ('STATUS_CHANGED','NOTE','REPLIED')
    or p_new_status is null or p_new_status not in ('NEW','IN_PROGRESS','ANSWERED','ARCHIVED')
    or length(coalesce(v_body,''))>5000
    or (p_event_type in ('NOTE','REPLIED') and length(coalesce(v_body,''))<2) then
    raise exception 'INVALID_CONTACT_UPDATE' using errcode='22023';
  end if;
  select status into v_old from public.contact_messages where id=p_message_id for update;
  if not found then raise exception 'CONTACT_MESSAGE_NOT_FOUND' using errcode='P0002'; end if;
  if p_event_type='STATUS_CHANGED' and v_old=p_new_status then
    raise exception 'CONTACT_STATUS_UNCHANGED' using errcode='23514';
  end if;
  update public.contact_messages
  set status=p_new_status,assigned_to=coalesce(assigned_to,v_actor),updated_at=now()
  where id=p_message_id;
  insert into public.contact_message_events(message_id,actor_user_id,event_type,old_status,new_status,body)
  values(p_message_id,v_actor,p_event_type,v_old,p_new_status,v_body);
end;
$function$;
revoke all on function public.admin_handle_contact_message(uuid,text,text,text) from public,anon;
grant execute on function public.admin_handle_contact_message(uuid,text,text,text) to authenticated;

create or replace function public.notify_contact_message_received()
returns trigger language plpgsql security definer set search_path=pg_catalog,public,pg_temp
as $function$
begin
  begin
    insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
    select pm.user_id,'CONTACT_MESSAGE','Nova mensagem de contacto',
      left(new.name,120)||' escreveu sobre "'||left(new.subject,120)||'".','CONTACT_MESSAGE',new.id
    from public.platform_members pm
    where public.platform_member_has_permission(pm.user_id,'support.manage');
  exception when others then
    -- The visitor's message must be kept even if the alert cannot be delivered.
    perform public.record_notification_delivery_failure('contacts','notify_contact_message_received','CONTACT_MESSAGE',new.id,SQLSTATE);
  end;
  return new;
end;
$function$;
revoke all on function public.notify_contact_message_received() from public,anon,authenticated;
drop trigger if exists notify_contact_message_received_trigger on public.contact_messages;
create trigger notify_contact_message_received_trigger after insert on public.contact_messages
for each row execute function public.notify_contact_message_received();
