-- Granular internal platform RBAC. Partner organisations remain records, not staff identities.
-- This migration is additive and preserves legacy role values for a controlled transition.

alter table public.platform_members
  drop constraint if exists platform_members_role_check;

alter table public.platform_members
  add constraint platform_members_role_check
  check (role = any (array[
    'super_admin'::text,
    'system_admin'::text,
    'operations_manager'::text,
    'content_manager'::text,
    'commercial_manager'::text,
    'partnerships_manager'::text,
    'intelligence_analyst'::text,
    'auditor'::text,
    'admin'::text,
    'operator'::text,
    'support'::text
  ]));

create table if not exists public.platform_role_permissions (
  role text not null,
  permission text not null,
  created_at timestamptz not null default now(),
  constraint platform_role_permissions_pkey primary key (role, permission),
  constraint platform_role_permissions_role_check check (role = any (array[
    'system_admin'::text,
    'operations_manager'::text,
    'content_manager'::text,
    'commercial_manager'::text,
    'partnerships_manager'::text,
    'intelligence_analyst'::text,
    'auditor'::text,
    'admin'::text,
    'operator'::text,
    'support'::text
  ]))
);

alter table public.platform_role_permissions enable row level security;
revoke all on table public.platform_role_permissions from public, anon, authenticated;

insert into public.platform_role_permissions (role, permission)
select role, permission
from (values
  ('system_admin','platform.dashboard.view'),
  ('system_admin','platform.users.view'),
  ('system_admin','platform.audit.view'),
  ('system_admin','businesses.view'),
  ('system_admin','businesses.manage'),
  ('system_admin','listings.view'),
  ('system_admin','listings.manage'),
  ('system_admin','opportunities.view'),
  ('system_admin','opportunities.manage'),
  ('system_admin','content.manage'),
  ('system_admin','commercial.manage'),
  ('system_admin','partners.view'),
  ('system_admin','partners.manage'),
  ('system_admin','partners.contracts.manage'),
  ('system_admin','partners.exclusivity.manage'),
  ('system_admin','partners.campaigns.manage'),
  ('system_admin','partners.referrals.manage'),
  ('system_admin','partners.intelligence.view'),
  ('system_admin','partners.reports.manage'),
  ('system_admin','analytics.view'),

  ('operations_manager','platform.dashboard.view'),
  ('operations_manager','businesses.view'),
  ('operations_manager','businesses.manage'),
  ('operations_manager','listings.view'),
  ('operations_manager','listings.manage'),
  ('operations_manager','opportunities.view'),
  ('operations_manager','opportunities.manage'),

  ('content_manager','platform.dashboard.view'),
  ('content_manager','listings.view'),
  ('content_manager','listings.manage'),
  ('content_manager','content.manage'),

  ('commercial_manager','platform.dashboard.view'),
  ('commercial_manager','businesses.view'),
  ('commercial_manager','businesses.manage'),
  ('commercial_manager','commercial.manage'),
  ('commercial_manager','partners.view'),
  ('commercial_manager','partners.referrals.manage'),

  ('partnerships_manager','platform.dashboard.view'),
  ('partnerships_manager','partners.view'),
  ('partnerships_manager','partners.manage'),
  ('partnerships_manager','partners.contracts.manage'),
  ('partnerships_manager','partners.exclusivity.manage'),
  ('partnerships_manager','partners.campaigns.manage'),
  ('partnerships_manager','partners.referrals.manage'),
  ('partnerships_manager','partners.intelligence.view'),
  ('partnerships_manager','partners.reports.manage'),

  ('intelligence_analyst','platform.dashboard.view'),
  ('intelligence_analyst','partners.view'),
  ('intelligence_analyst','partners.intelligence.view'),
  ('intelligence_analyst','analytics.view'),

  ('auditor','platform.dashboard.view'),
  ('auditor','platform.audit.view'),
  ('auditor','partners.view'),
  ('auditor','analytics.view'),

  -- Compatibility mappings; new staff assignments should use the named roles above.
  ('admin','platform.dashboard.view'),
  ('admin','platform.users.view'),
  ('admin','platform.audit.view'),
  ('admin','businesses.view'),
  ('admin','businesses.manage'),
  ('admin','listings.view'),
  ('admin','listings.manage'),
  ('admin','opportunities.view'),
  ('admin','opportunities.manage'),
  ('admin','content.manage'),
  ('admin','commercial.manage'),
  ('admin','partners.view'),
  ('admin','partners.manage'),
  ('admin','partners.contracts.manage'),
  ('admin','partners.exclusivity.manage'),
  ('admin','partners.campaigns.manage'),
  ('admin','partners.referrals.manage'),
  ('admin','partners.intelligence.view'),
  ('admin','partners.reports.manage'),

  ('operator','platform.dashboard.view'),
  ('operator','businesses.view'),
  ('operator','listings.view'),
  ('operator','opportunities.view')
) as permissions(role, permission)
on conflict (role, permission) do nothing;

create or replace function public.has_platform_permission(p_permission text)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select case
    when auth.uid() is null or p_permission is null or length(p_permission) > 120 then false
    when exists (
      select 1
      from public.platform_members pm
      where pm.user_id = auth.uid()
        and pm.active = true
        and pm.role = 'super_admin'
    ) then true
    else exists (
      select 1
      from public.platform_members pm
      join public.platform_role_permissions rp on rp.role = pm.role
      where pm.user_id = auth.uid()
        and pm.active = true
        and rp.permission = p_permission
    )
  end;
$$;

revoke all on function public.has_platform_permission(text) from public, anon;
grant execute on function public.has_platform_permission(text) to authenticated;
