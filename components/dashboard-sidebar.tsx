import { createClient } from "@/lib/supabase/server";
import { DashboardSidebarNav } from "@/components/dashboard-sidebar-nav";
import { AccountFoot } from "@/components/account-foot";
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
  const [{ count: unreadNotifications }, { data: profile }] = user
    ? await Promise.all([
      supabase.from("notifications").select("id", { count: "exact", head: true }).eq("user_id", user.id).is("read_at", null),
      supabase.from("profiles").select("full_name").eq("id", user.id).maybeSingle(),
    ])
    : [{ count: 0 }, { data: null }];
  const access = { platformAccess, canViewPlatformDashboard, canViewPartners, canManagePartners, canManageCommercial, unreadNotifications: unreadNotifications ?? 0 };
  const accountName = profile?.full_name?.trim() || "A minha conta";

  return (
    <>
      <DashboardMobileMenu {...access} accountName={accountName} accountDetail={user?.email} />
      <aside className="dashboard-sidebar">
        <DashboardSidebarNav {...access} label="Navegação da área privada" />
        <AccountFoot name={accountName} detail={user?.email} />
      </aside>
    </>
  );
}
