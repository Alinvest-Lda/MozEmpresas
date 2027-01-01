import { createClient } from "@/lib/supabase/server";
import { redirect } from "next/navigation";
import { requireCompletedSecondFactor, requireStaffSecondFactor, secondFactorState } from "@/lib/auth/second-factor";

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
  "support.manage",
  "commercial.manage",
  "trust.review",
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
    "opportunities.view", "opportunities.manage", "content.manage", "support.manage", "commercial.manage",
    "partners.view", "partners.manage", "partners.contracts.manage",
    "partners.exclusivity.manage", "partners.campaigns.manage", "partners.referrals.manage",
    "partners.intelligence.view", "partners.reports.manage", "analytics.view",
  ],
  operations_manager: [
    "platform.dashboard.view", "businesses.view", "businesses.manage",
    "listings.view", "listings.manage", "opportunities.view", "opportunities.manage", "support.manage", "trust.review",
  ],
  content_manager: ["platform.dashboard.view", "listings.view", "listings.manage", "content.manage"],
  commercial_manager: [
    "platform.dashboard.view", "businesses.view", "businesses.manage",
    "commercial.manage", "trust.review", "partners.view", "partners.referrals.manage",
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
  // Legacy role values remain parseable but receive no implicit privileges.
  admin: [],
  operator: [],
  support: [],
};

export function hasPlatformRolePermission(role: unknown, permission: PlatformPermission): boolean {
  return typeof role === "string" && (PLATFORM_ROLE_PERMISSIONS[role] ?? []).includes(permission);
}

/** Same shape as getSuperAdminContext, for screens and actions open to a specific permission. */
export async function getPlatformPermissionContext(permission: PlatformPermission) {
  const supabase = await createClient();
  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError || !user) return { supabase, user: null, authorized: false };
  const { data, error } = await supabase.rpc("has_platform_permission", { p_permission: permission });
  return { supabase, user, authorized: !error && data === true && await secondFactorState(supabase, user) === "DONE" };
}

/** Role of the current internal member, for navigation only. Access is always checked per permission. */
export async function getCurrentPlatformRole(): Promise<string | null> {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return null;
  const { data } = await supabase.from("platform_members").select("role,active").eq("user_id", user.id).maybeSingle();
  return data?.active === true ? data.role : null;
}

export async function hasCurrentPlatformPermission(permission: PlatformPermission): Promise<boolean> {
  const supabase = await createClient();
  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError || !user) return false;

  const { data, error } = await supabase.rpc("has_platform_permission", {
    p_permission: permission,
  });
  return !error && data === true && await secondFactorState(supabase, user) === "DONE";
}

export async function requirePlatformPermission(
  permission: PlatformPermission,
  nextPath = "/dashboard/admin",
) {
  const supabase = await createClient();
  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError || !user) redirect(`/login?next=${encodeURIComponent(nextPath)}`);

  await requireCompletedSecondFactor(supabase, user, nextPath);
  const { data, error } = await supabase.rpc("has_platform_permission", {
    p_permission: permission,
  });
  // The internal area itself sends everyone else to their own dashboard.
  if (error || data !== true) redirect(permission === "platform.dashboard.view" ? "/dashboard" : "/dashboard/admin");
  await requireStaffSecondFactor(supabase, user, nextPath);
  return user;
}
