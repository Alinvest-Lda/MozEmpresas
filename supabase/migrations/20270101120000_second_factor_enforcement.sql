-- An account with a verified second step has no identity in the database until
-- that step is completed in the current session. The check runs once, before
-- every API request, so it covers all existing policies and functions.
set lock_timeout = '10s';

-- Fails here, and not in production requests, if the Auth table cannot be read.
do $$ begin perform 1 from auth.mfa_factors limit 1; end $$;

create or replace function public.second_factor_satisfied() returns boolean
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select auth.uid() is null or coalesce(auth.jwt()->>'aal','')='aal2'
    or not exists(select 1 from auth.mfa_factors f where f.user_id=auth.uid() and f.status::text='verified');
$$;
revoke all on function public.second_factor_satisfied() from public, anon, authenticated;
grant execute on function public.second_factor_satisfied() to authenticated, service_role;

create or replace function public.enforce_second_factor() returns void
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if public.second_factor_satisfied() then return; end if;
  perform set_config('request.jwt.claims','{"role":"authenticated","aal":"aal1","second_factor_pending":true}',true);
end $$;
revoke all on function public.enforce_second_factor() from public;
-- The API runs this with the role of each request.
grant execute on function public.enforce_second_factor() to anon, authenticated, service_role;

do $$ begin
  if exists(select 1 from pg_roles where rolname='authenticator') then
    alter role authenticator set pgrst.db_pre_request = 'public.enforce_second_factor';
    notify pgrst, 'reload config';
    notify pgrst, 'reload schema';
  end if;
end $$;

-- Files and live updates do not pass through the API above.
drop policy if exists "second step before file access" on storage.objects;
create policy "second step before file access" on storage.objects as restrictive for all to authenticated
  using ((select public.second_factor_satisfied())) with check ((select public.second_factor_satisfied()));
drop policy if exists "second step before staff access" on public.platform_members;
create policy "second step before staff access" on public.platform_members as restrictive for select to authenticated
  using ((select public.second_factor_satisfied()));

-- Password recovery and this reset change no account status; the old rule made
-- the recovery record fail every time.
alter table public.account_admin_audit_log alter column status_to drop not null;
alter table public.account_admin_audit_log drop constraint if exists account_admin_audit_log_action_check;
alter table public.account_admin_audit_log add constraint account_admin_audit_log_action_check check (action = any (array[
  'SELF_DEACTIVATED','SELF_DELETION_REQUESTED','ADMIN_SUSPENDED','ADMIN_REACTIVATED','ADMIN_DELETION_REQUESTED',
  'ADMIN_DELETION_REQUEST_CANCELLED','ADMIN_PASSWORD_RECOVERY_REQUESTED','ADMIN_SECOND_FACTOR_RESET']));

-- Records the decision and ends open sessions; the factor itself is removed by
-- the Auth service right after.
create or replace function public.admin_authorize_second_factor_reset(p_user_id uuid,p_reason text) returns void
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare v_actor uuid:=auth.uid(); v_reason text:=btrim(coalesce(p_reason,''));
begin
  if v_actor is null or not public.is_super_admin() or v_actor=p_user_id then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  if length(v_reason) not between 8 and 500 then raise exception 'INVALID_REASON' using errcode='22023'; end if;
  if not exists(select 1 from auth.mfa_factors where user_id=p_user_id) then raise exception 'SECOND_FACTOR_NOT_FOUND' using errcode='P0002'; end if;
  insert into public.account_admin_audit_log(actor_user_id,target_user_id,action,status_from,status_to,metadata)
  values(v_actor,p_user_id,'ADMIN_SECOND_FACTOR_RESET',null,null,jsonb_build_object('reason',v_reason));
  insert into public.notifications(user_id,type,title,body,resource_type,resource_id)
  values(p_user_id,'ACCOUNT_GOVERNANCE','Verificação em dois passos retirada',
    'A administração retirou a verificação em dois passos da sua conta. Active-a de novo ao entrar. Se não pediu esta alteração, contacte o suporte.','ACCOUNT',p_user_id);
  delete from auth.sessions where user_id=p_user_id;
end $$;
revoke all on function public.admin_authorize_second_factor_reset(uuid,text) from public, anon, authenticated;
grant execute on function public.admin_authorize_second_factor_reset(uuid,text) to authenticated;
