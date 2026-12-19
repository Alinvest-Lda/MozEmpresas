-- F3.76: create institutional partner contacts and promote the primary contact atomically.
-- The account row lock serializes primary-contact changes for the same partner.
create or replace function public.admin_create_partner_contact_f376(
  p_account_id uuid,
  p_full_name text,
  p_role_title text,
  p_email text,
  p_phone text,
  p_is_primary boolean,
  p_is_billing_contact boolean,
  p_receives_reports boolean
)
returns uuid
language plpgsql
security invoker
set search_path=pg_catalog,public,auth,pg_temp
as $$
declare
  v_actor uuid:=auth.uid();
  v_contact_id uuid;
  v_account_status text;
begin
  if v_actor is null or not public.is_super_admin() then
    raise exception 'FORBIDDEN' using errcode='42501';
  end if;

  if p_account_id is null
    or length(trim(coalesce(p_full_name,''))) not between 2 and 160
    or (nullif(trim(coalesce(p_email,'')),'') is null and nullif(trim(coalesce(p_phone,'')),'') is null)
  then
    raise exception 'INVALID_PARTNER_CONTACT' using errcode='22023';
  end if;

  -- Serialize all contact writes for this partner before changing the primary flag.
  select status into v_account_status
  from public.partner_accounts
  where id=p_account_id
  for update;

  if not found or v_account_status is distinct from 'ACTIVE' then
    raise exception 'PARTNER_ACCOUNT_NOT_ACTIVE' using errcode='23514';
  end if;

  perform set_config('app.partner_change_reason','Contacto institucional criado através do backoffice',true);

  if coalesce(p_is_primary,false) then
    update public.partner_contacts
    set is_primary=false, updated_at=now()
    where account_id=p_account_id and active=true and is_primary=true;
  end if;

  insert into public.partner_contacts(
    account_id,full_name,role_title,email,phone,is_primary,
    is_billing_contact,receives_reports,active,created_by
  ) values (
    p_account_id,trim(p_full_name),nullif(trim(coalesce(p_role_title,'')),''),
    nullif(lower(trim(coalesce(p_email,''))),''),
    nullif(trim(coalesce(p_phone,'')),''),
    coalesce(p_is_primary,false),coalesce(p_is_billing_contact,false),
    coalesce(p_receives_reports,true),true,v_actor
  )
  returning id into v_contact_id;

  return v_contact_id;
end;
$$;

revoke all on function public.admin_create_partner_contact_f376(uuid,text,text,text,text,boolean,boolean,boolean) from public,anon;
grant execute on function public.admin_create_partner_contact_f376(uuid,text,text,text,text,boolean,boolean,boolean) to authenticated;
