import Link from "next/link";
import { signOut } from "@/lib/auth/actions";
import { createClient } from "@/lib/supabase/server";
import { DashboardSidebarNav } from "@/components/dashboard-sidebar-nav";
import { DashboardMobileMenu } from "@/components/dashboard-mobile-menu";

export async function DashboardSidebar() {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  const { data: platformMember } = user
    ? await supabase.from("platform_members").select("role,active").eq("user_id", user.id).maybeSingle()
    : { data: null };
  const platformAccess = platformMember?.active ? platformMember.role : null;
  let canViewPlatformDashboard = false;
  let canViewPartners = false;
  let canManagePartners = false;
  let canManageCommercial = false;
  if (platformAccess) {
    const [dashboardPermission, partnerViewPermission, partnerManagePermission, commercialPermission] = await Promise.all([
      supabase.rpc("has_platform_permission", { p_permission: "platform.dashboard.view" }),
      supabase.rpc("has_platform_permission", { p_permission: "partners.view" }),
      supabase.rpc("has_platform_permission", { p_permission: "partners.manage" }),
      supabase.rpc("has_platform_permission", { p_permission: "commercial.manage" }),
    ]);
    canViewPlatformDashboard = dashboardPermission.data === true;
    canViewPartners = partnerViewPermission.data === true;
    canManagePartners = partnerManagePermission.data === true;
    canManageCommercial = commercialPermission.data === true;
  }
  const { count: unreadNotifications } = user
    ? await supabase.from("notifications").select("id", { count: "exact", head: true }).eq("user_id", user.id).is("read_at", null)
    : { count: 0 };

  return (
    <>
      <DashboardMobileMenu platformAccess={platformAccess} canViewPlatformDashboard={canViewPlatformDashboard} canViewPartners={canViewPartners} canManagePartners={canManagePartners} canManageCommercial={canManageCommercial} unreadNotifications={unreadNotifications ?? 0} />
      <aside className="dashboard-sidebar">
      <div className="dashboard-brand"><small>{platformAccess === "super_admin" ? "Administração global" : "Área empresarial"}</small><strong>MozEmpresas</strong></div>
      <DashboardSidebarNav platformAccess={platformAccess} canViewPlatformDashboard={canViewPlatformDashboard} canViewPartners={canViewPartners} canManagePartners={canManagePartners} canManageCommercial={canManageCommercial} unreadNotifications={unreadNotifications ?? 0} />
      <div className="dashboard-user">
        <Link className="dashboard-account-link" href="/dashboard/conta">A minha conta</Link>
        <form action={signOut} className="dashboard-signout-form"><button className="btn header-signout full" type="submit">Sair</button></form>
      </div>
      </aside>
    </>
  );
}
