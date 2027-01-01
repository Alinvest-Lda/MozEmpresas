import type { SupabaseClient } from "@supabase/supabase-js";
import { PLATFORM_ROLE_PERMISSIONS } from "@/lib/auth/platform-permissions";

/** First page after signing in. Null when the internal role cannot be read. */
export async function landingPath(supabase: SupabaseClient, userId: string, requestedNext: string | null): Promise<string | null> {
  const { data: member, error } = await supabase.from("platform_members").select("role,active").eq("user_id", userId).maybeSingle();
  if (error) return null;
  const active = member?.active === true;
  if (active && member.role === "super_admin") {
    const internal = requestedNext && (requestedNext === "/dashboard/admin" || requestedNext.startsWith("/dashboard/admin/")
      || requestedNext === "/admin/parceiros" || requestedNext === "/redefinir-password");
    return internal ? requestedNext : "/dashboard/admin";
  }
  const staff = active && (PLATFORM_ROLE_PERMISSIONS[member.role] ?? []).includes("platform.dashboard.view");
  return requestedNext || (staff ? "/dashboard/admin" : "/dashboard");
}
