-- Keep temporary schemas behind trusted schemas for this authenticated SECURITY DEFINER helper.
-- All table and auth references remain explicitly schema-qualified in the function body.
alter function public.has_platform_permission(text)
  set search_path = public, auth, pg_temp;
