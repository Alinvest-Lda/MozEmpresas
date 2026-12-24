import { createClient } from "@/lib/supabase/server";
import { redirect } from "next/navigation";

export const PLATFORM_PERMISSION_KEYS = [
  "platform.dashboard.view",
  "platform.users.view",
  "platform.users.manage",
  "platform.roles.manage",
  "platform.audit.view",
  "businesses.view",
  "businesses.manage",
  "listings.view",
  "listings.manage",
  "opportunities.view",
  "opportunities.manage",
  "content.manage",
  "commercial.manage",
  "partners.view",
  "partners.manage",
  "partners.contracts.manage",
  "partners.contracts.approve",
  "partners.exclusivity.manage",
  "partners.exclusivity.approve",
  "partners.campaigns.manage",
  "partners.referrals.manage",
  "partners.intelligence.view",
  "partners.reports.manage",
  "analytics.view",
  "system.settings.manage",
] as const;

export type PlatformPermission = (typeof PLATFORM_PERMISSION_KEYS)[number];

export const PLATFORM_ROLE_PERMISSIONS: Readonly<Record<string, readonly PlatformPermission[]>> = {
  super_admin: PLATFORM_PERMISSION_KEYS,
  system_admin: [
    "platform.dashboard.view", "platform.users.view", "platform.audit.view",
    "businesses.view", "businesses.manage", "listings.view", "listings.manage",
    "opportunities.view", "opportunities.manage", "content.manage", "commercial.manage",
    "partners.view", "partners.manage", "partners.contracts.manage",
    "partners.exclusivity.manage", "partners.campaigns.manage", "partners.referrals.manage",
    "partners.intelligence.view", "partners.reports.manage", "analytics.view",
  ],
  operations_manager: [
    "platform.dashboard.view", "businesses.view", "businesses.manage",
    "listings.view", "listings.manage", "opportunities.view", "opportunities.manage",
  ],
  content_manager: ["platform.dashboard.view", "listings.view", "listings.manage", "content.manage"],
  commercial_manager: [
    "platform.dashboard.view", "businesses.view", "businesses.manage",
    "commercial.manage", "partners.view", "partners.referrals.manage",
  ],
  partnerships_manager: [
    "platform.dashboard.view", "partners.view", "partners.manage",
    "partners.contracts.manage", "partners.exclusivity.manage",
    "partners.campaigns.manage", "partners.referrals.manage",
    "partners.intelligence.view", "partners.reports.manage",
  ],
  intelligence_analyst: [
    "platform.dashboard.view", "partners.view", "partners.intelligence.view", "analytics.view",
  ],
  auditor: ["platform.dashboard.view", "platform.audit.view", "partners.view", "analytics.view"],
  // Compatibility aliases for records created before the granular RBAC model.
  admin: [
    "platform.dashboard.view", "platform.users.view", "platform.audit.view",
    "businesses.view", "businesses.manage", "listings.view", "listings.manage",
    "opportunities.view", "opportunities.manage", "content.manage", "commercial.manage",
    "partners.view", "partners.manage", "partners.contracts.manage",
    "partners.exclusivity.manage", "partners.campaigns.manage", "partners.referrals.manage",
    "partners.intelligence.view", "partners.reports.manage", "analytics.view",
  ],
  operator: [
    "platform.dashboard.view", "businesses.view", "listings.view", "opportunities.view",
  ],
};

export function hasPlatformRolePermission(role: unknown, permission: PlatformPermission): boolean {
  return typeof role === "string" && (PLATFORM_ROLE_PERMISSIONS[role] ?? []).includes(permission);
}

export async function hasCurrentPlatformPermission(permission: PlatformPermission): Promise<boolean> {
  const supabase = await createClient();
  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError || !user) return false;

  const { data, error } = await supabase.rpc("has_platform_permission", {
    p_permission: permission,
  });
  return !error && data === true;
}

export async function requirePlatformPermission(
  permission: PlatformPermission,
  nextPath = "/dashboard/admin",
) {
  const supabase = await createClient();
  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError || !user) redirect(`/login?next=${encodeURIComponent(nextPath)}`);

  const { data, error } = await supabase.rpc("has_platform_permission", {
    p_permission: permission,
  });
  if (error || data !== true) redirect("/dashboard");
  return user;
}
