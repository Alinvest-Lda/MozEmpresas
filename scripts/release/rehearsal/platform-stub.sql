-- Minimal stand-in for the Supabase-managed roles, schemas and extensions.
do $$ declare r text; begin
  foreach r in array array['anon','authenticated','service_role','supabase_admin','authenticator','supabase_auth_admin'] loop
    if not exists(select 1 from pg_roles where rolname=r) then execute format('create role %I nologin%s',r,case when r='service_role' then ' bypassrls' else '' end); end if;
  end loop;
end $$;
create schema auth; create schema storage; create schema extensions; create schema vault; create schema cron; create schema net; create schema realtime;
create extension pgcrypto with schema extensions; create extension pg_trgm; create extension "uuid-ossp" with schema extensions; create extension unaccent;create extension citext;
create table auth.users(id uuid primary key default gen_random_uuid(), email text, raw_user_meta_data jsonb default '{}', raw_app_meta_data jsonb default '{}', email_confirmed_at timestamptz, last_sign_in_at timestamptz, created_at timestamptz default now(), updated_at timestamptz default now(), phone text, banned_until timestamptz, deleted_at timestamptz);
create table auth.sessions(id uuid primary key, user_id uuid, created_at timestamptz, updated_at timestamptz);
create table auth.refresh_tokens(id bigserial primary key, user_id text, session_id uuid, revoked boolean);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function auth.role() returns text language sql stable as $$select current_setting('request.jwt.claim.role',true)$$;
create function auth.jwt() returns jsonb language sql stable as $$select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb$$;
create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[],created_at timestamptz default now(),updated_at timestamptz default now());
create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text,owner uuid,owner_id text,metadata jsonb,created_at timestamptz default now(),updated_at timestamptz default now(),path_tokens text[]);
alter table storage.objects enable row level security;
create function storage.foldername(name text) returns text[] language sql immutable as $$select (string_to_array(name,'/'))[1:array_length(string_to_array(name,'/'),1)-1]$$;
create function storage.filename(name text) returns text language sql immutable as $$select split_part(name,'/',-1)$$;
create function storage.extension(name text) returns text language sql immutable as $$select split_part(name,'.',-1)$$;
create table vault.secrets(id uuid primary key default gen_random_uuid(),name text,secret text,description text); create view vault.decrypted_secrets as select *,secret decrypted_secret from vault.secrets;
create function vault.create_secret(a text,b text default null,c text default '') returns uuid language sql as $$insert into vault.secrets(secret,name,description) values(a,b,c) returning id$$;
create function vault.update_secret(i uuid,a text default null,b text default null,c text default null) returns void language sql as $$update vault.secrets set secret=coalesce(a,secret) where id=i$$;
create table cron.job(jobid bigserial primary key,jobname text,schedule text,command text,active boolean default true);
create function cron.schedule(a text,b text,c text) returns bigint language sql as $$insert into cron.job(jobname,schedule,command) values(a,b,c) returning jobid$$;
create function cron.unschedule(a text) returns boolean language sql as $$delete from cron.job where jobname=a; select true$$;
create function cron.unschedule(a bigint) returns boolean language sql as $$delete from cron.job where jobid=a; select true$$;
create publication supabase_realtime;
grant usage on schema public,auth,storage,extensions to anon,authenticated,service_role;
alter default privileges in schema public grant all on tables to anon,authenticated,service_role; alter default privileges in schema public grant execute on functions to anon,authenticated,service_role;
