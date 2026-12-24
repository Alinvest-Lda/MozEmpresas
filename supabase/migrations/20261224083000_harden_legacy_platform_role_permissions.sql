-- Fail closed for legacy staff roles after the granular RBAC transition.
-- Legacy labels remain valid for historical membership rows, but no longer
-- confer platform privileges merely because of their old broad role names.
delete from public.platform_role_permissions
where role in ('admin','operator','support');

-- System administration is technical/platform governance, not commercial
-- settlement or financial approval.
delete from public.platform_role_permissions
where role='system_admin'
  and permission='commercial.manage';
