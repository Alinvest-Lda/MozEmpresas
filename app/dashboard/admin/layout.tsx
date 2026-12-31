import { AdminShell } from "@/components/admin/admin-shell";
import { getCurrentPlatformRole, PLATFORM_ROLE_PERMISSIONS, requirePlatformPermission } from "@/lib/auth/platform-permissions";

export default async function AdminLayout({ children }: { children: React.ReactNode }) {
  await requirePlatformPermission("platform.dashboard.view", "/dashboard/admin");
  const role = await getCurrentPlatformRole();
  return <AdminShell isSuperAdmin={role === "super_admin"} permissions={PLATFORM_ROLE_PERMISSIONS[role ?? ""] ?? []}>{children}</AdminShell>;
}
