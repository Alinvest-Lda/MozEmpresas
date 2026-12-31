-- Minimal stand-in for the other Supabase-managed schemas and extensions.
create schema extensions; create schema vault; create schema cron; create schema net; create schema realtime;
create extension pgcrypto with schema extensions; create extension pg_trgm; create extension "uuid-ossp" with schema extensions; create extension unaccent;create extension citext;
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
