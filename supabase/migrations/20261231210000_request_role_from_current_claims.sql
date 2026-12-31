-- The API no longer publishes request.jwt.claim.role/.sub: the token arrives as
-- one JSON value in request.jwt.claims. Functions that read the old settings
-- refused every caller, including the server, so the M-Pesa gateway could never
-- load its configuration. auth.role() and auth.uid() read both forms.
do $migration$
declare
  v_proc record;
  v_definition text;
begin
  for v_proc in
    select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname in ('public','private') and p.prokind='f'
      and p.prosrc ~ 'request\.jwt\.claim\.(role|sub)'
  loop
    v_definition:=pg_get_functiondef(v_proc.oid);
    v_definition:=regexp_replace(v_definition,$r$current_setting\(\s*'request\.jwt\.claim\.role'(::text)?\s*,\s*true\s*\)$r$,'auth.role()','g');
    v_definition:=regexp_replace(v_definition,$r$current_setting\(\s*'request\.jwt\.claim\.sub'(::text)?\s*,\s*true\s*\)$r$,'auth.uid()::text','g');
    execute v_definition;
  end loop;
  if exists(
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname in ('public','private') and p.prosrc ~ 'request\.jwt\.claim\.'
  ) then
    raise exception 'REQUEST_CLAIM_READER_NOT_CONVERTED';
  end if;
end
$migration$;
