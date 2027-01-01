-- Important notifications also leave by email, through a queue that never
-- blocks the operation that produced them.
set lock_timeout = '10s';

create table if not exists public.notification_preferences(
  user_id uuid primary key references auth.users(id) on delete cascade,
  email_enabled boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.notification_preferences enable row level security;
revoke all on public.notification_preferences from public, anon, authenticated;
grant select, insert, update on public.notification_preferences to authenticated;
grant all on public.notification_preferences to service_role;
drop policy if exists "own notification preferences" on public.notification_preferences;
create policy "own notification preferences" on public.notification_preferences for all to authenticated
  using (user_id=(select auth.uid())) with check (user_id=(select auth.uid()));

create table if not exists public.notification_emails(
  notification_id uuid primary key references public.notifications(id) on delete cascade,
  status text not null default 'PENDING' check (status in ('PENDING','SENDING','SENT','FAILED','SKIPPED')),
  attempts smallint not null default 0,
  next_attempt_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  last_error text check (length(last_error)<=200)
);
create index if not exists notification_emails_queue_idx on public.notification_emails(next_attempt_at) where status in ('PENDING','SENDING');
alter table public.notification_emails enable row level security;
revoke all on public.notification_emails from public, anon, authenticated;
grant all on public.notification_emails to service_role;

create or replace function private.queue_notification_email() returns trigger
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if new.type not in ('ACCOUNT_GOVERNANCE','ADVERTISING','BUSINESS_GOVERNANCE','BUSINESS_LIFECYCLE','BUSINESS_TRUST','COMMERCIAL_DEADLINE',
    'CONTACT_MESSAGE','LISTING_STATUS','OPPORTUNITY_APPLICATION','OPPORTUNITY_APPLICATION_STATUS','OPPORTUNITY_STATUS','ORDER','PAYMENT',
    'SERVICE_REQUEST','SERVICE_REQUEST_UPDATED','SUPPORT','SUPPORT_REPLY') then return new; end if;
  -- Decisions about the account itself are always sent.
  if new.type<>'ACCOUNT_GOVERNANCE' and exists(select 1 from public.notification_preferences where user_id=new.user_id and not email_enabled) then return new; end if;
  begin
    insert into public.notification_emails(notification_id) values(new.id) on conflict do nothing;
  exception when others then
    raise warning 'Notification % could not be queued for email: %',new.id,sqlstate;
  end;
  return new;
end $$;
revoke all on function private.queue_notification_email() from public, anon, authenticated;
drop trigger if exists queue_notification_email on public.notifications;
create trigger queue_notification_email after insert on public.notifications for each row execute function private.queue_notification_email();

create or replace function public.claim_notification_emails(p_limit integer default 25)
returns table(notification_id uuid,email text,title text,body text,notification_type text)
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if coalesce(auth.role(),'')<>'service_role' then raise exception 'SERVICE_ROLE_REQUIRED' using errcode='42501'; end if;
  -- Old news is not worth an email, and read notifications need none.
  update public.notification_emails e set status='SKIPPED' from public.notifications n
    where n.id=e.notification_id and e.status='PENDING' and (e.created_at<now()-interval '3 days' or n.read_at is not null);
  return query
    with picked as (
      select e.notification_id as id from public.notification_emails e
      where (e.status='PENDING' and e.next_attempt_at<=now()) or (e.status='SENDING' and e.next_attempt_at<=now())
      order by e.next_attempt_at limit greatest(1,least(coalesce(p_limit,25),50)) for update skip locked
    ), taken as (
      -- A worker that dies leaves the message available again after ten minutes.
      update public.notification_emails e set status='SENDING',attempts=e.attempts+1,next_attempt_at=now()+interval '10 minutes'
      from picked where e.notification_id=picked.id returning e.notification_id as id
    )
    select n.id,u.email::text,n.title,n.body,n.type from taken join public.notifications n on n.id=taken.id join auth.users u on u.id=n.user_id;
end $$;

create or replace function public.finish_notification_email(p_notification_id uuid,p_sent boolean,p_error text default null)
returns void language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if coalesce(auth.role(),'')<>'service_role' then raise exception 'SERVICE_ROLE_REQUIRED' using errcode='42501'; end if;
  update public.notification_emails set
    status=case when p_sent then 'SENT' when attempts>=5 then 'FAILED' else 'PENDING' end,
    sent_at=case when p_sent then now() end,
    next_attempt_at=now()+make_interval(mins=>(5*power(3,greatest(attempts-1,0)))::integer),
    last_error=case when p_sent then null else left(p_error,200) end
  where notification_id=p_notification_id and status='SENDING';
end $$;

create or replace function public.admin_notification_email_summary() returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if not public.is_super_admin() then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  return jsonb_build_object(
    'pending',(select count(*) from public.notification_emails where status in ('PENDING','SENDING')),
    'sent',(select count(*) from public.notification_emails where status='SENT' and sent_at>now()-interval '30 days'),
    'failed',(select count(*) from public.notification_emails where status='FAILED'),
    'last_sent_at',(select max(sent_at) from public.notification_emails),
    'scheduled',exists(select 1 from vault.decrypted_secrets where name='mozempresas_notification_email_endpoint'));
end $$;

create or replace function public.admin_retry_notification_emails() returns integer
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare v_count integer;
begin
  if not public.is_super_admin() then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  update public.notification_emails set status='PENDING',attempts=0,next_attempt_at=now(),created_at=now(),last_error=null where status='FAILED';
  get diagnostics v_count = row_count;
  return v_count;
end $$;

-- The database calls the application every five minutes while there is something
-- to send. Address and token live in the Vault; until they exist nothing leaves.
create or replace function public.configure_notification_email_dispatch(p_endpoint text,p_token text) returns void
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare v_item record; v_id uuid;
begin
  if coalesce(auth.role(),'')<>'service_role' then raise exception 'SERVICE_ROLE_REQUIRED' using errcode='42501'; end if;
  if p_endpoint !~ '^https://[a-z0-9.-]+/api/notificacoes/emails$' or length(coalesce(p_token,''))<24 then raise exception 'INVALID_DISPATCH_CONFIGURATION' using errcode='22023'; end if;
  for v_item in select * from (values('mozempresas_notification_email_endpoint',p_endpoint),('mozempresas_notification_email_token',p_token)) as v(name,value) loop
    select id into v_id from vault.decrypted_secrets where name=v_item.name limit 1;
    if v_id is null then perform vault.create_secret(v_item.value,v_item.name,'Notification email dispatch');
    else perform vault.update_secret(v_id,v_item.value,v_item.name,'Notification email dispatch'); end if;
  end loop;
end $$;

create or replace function public.dispatch_notification_emails() returns boolean
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare v_endpoint text; v_token text;
begin
  if not exists(select 1 from public.notification_emails where status in ('PENDING','SENDING') and next_attempt_at<=now()) then return false; end if;
  select decrypted_secret into v_endpoint from vault.decrypted_secrets where name='mozempresas_notification_email_endpoint' limit 1;
  select decrypted_secret into v_token from vault.decrypted_secrets where name='mozempresas_notification_email_token' limit 1;
  if v_endpoint is null or v_token is null or not exists(select 1 from pg_extension where extname='pg_net') then return false; end if;
  execute 'select net.http_post(url := $1, body := ''{}''::jsonb, headers := $2, timeout_milliseconds := 30000)'
    using v_endpoint, jsonb_build_object('content-type','application/json','authorization','Bearer '||v_token);
  return true;
end $$;

revoke all on function public.claim_notification_emails(integer),public.finish_notification_email(uuid,boolean,text),
  public.admin_notification_email_summary(),public.admin_retry_notification_emails(),
  public.configure_notification_email_dispatch(text,text),public.dispatch_notification_emails() from public, anon, authenticated;
grant execute on function public.claim_notification_emails(integer),public.finish_notification_email(uuid,boolean,text),
  public.configure_notification_email_dispatch(text,text),public.dispatch_notification_emails() to service_role;
grant execute on function public.admin_notification_email_summary(),public.admin_retry_notification_emails() to authenticated, service_role;

do $$ begin
  if exists(select 1 from pg_available_extensions where name='pg_net') and not exists(select 1 from pg_extension where extname='pg_net') then
    execute 'create extension pg_net with schema extensions';
  end if;
  if to_regnamespace('cron') is not null then
    perform cron.unschedule(jobid) from cron.job where jobname='mozempresas-notification-emails';
    perform cron.schedule('mozempresas-notification-emails','*/5 * * * *','select public.dispatch_notification_emails();');
  end if;
end $$;
