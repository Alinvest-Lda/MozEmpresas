import { AdminShell } from "@/components/admin/admin-shell";
import { createClient } from "@/lib/supabase/server";
import { getCurrentPlatformRole, PLATFORM_ROLE_PERMISSIONS, requirePlatformPermission } from "@/lib/auth/platform-permissions";

export default async function AdminLayout({ children }: { children: React.ReactNode }) {
  await requirePlatformPermission("platform.dashboard.view", "/dashboard/admin");
  const role = await getCurrentPlatformRole();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  const { data: profile } = user ? await supabase.from("profiles").select("full_name").eq("id", user.id).maybeSingle() : { data: null };
  return <AdminShell accountName={profile?.full_name?.trim() || "A minha conta"} accountDetail={user?.email} isSuperAdmin={role === "super_admin"} permissions={PLATFORM_ROLE_PERMISSIONS[role ?? ""] ?? []}>{children}</AdminShell>;
}
