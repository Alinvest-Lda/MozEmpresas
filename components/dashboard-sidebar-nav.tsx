"use client";

import { useEffect } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { NavIcon } from "@/components/nav-icon";
import { isWorkspaceNavActive, workspaceNavGroups, type WorkspaceNavAccess } from "@/lib/navigation/dashboard";

/** The links of the private area: the same list in the fixed side navigation and in the drawer of small screens. */
export function DashboardSidebarNav({ unreadNotifications = 0, label, onNavigate, platformAccess, canViewPlatformDashboard, canViewPartners, canManagePartners, canManageCommercial }: WorkspaceNavAccess & { unreadNotifications?: number; label: string; onNavigate?: () => void }) {
  const pathname = usePathname() || "/dashboard";
  const groups = workspaceNavGroups({ platformAccess, canViewPlatformDashboard, canViewPartners, canManagePartners, canManageCommercial });
  // On short screens the current page may sit below the fold of the navigation.
  useEffect(() => { document.querySelector(".dashboard-sidebar .dashboard-nav-link.active")?.scrollIntoView({ block: "nearest" }); }, [pathname]);
  return (
    <nav className="dashboard-sidebar-nav" aria-label={label}>
      {groups.map((group) => (
        <div className="dashboard-nav-group" key={group.label}>
          <span>{group.label}</span>
          {group.links.map(([href, text]) => {
            const active = isWorkspaceNavActive(groups, pathname, href);
            return (
              <Link className={"dashboard-nav-link" + (active ? " active" : "")} href={href} key={href} aria-current={active ? "page" : undefined} onClick={onNavigate}>
                <NavIcon href={href} /><span>{text}</span>
                {href === "/dashboard/notificacoes" && unreadNotifications > 0 ? <b className="dashboard-nav-badge" aria-label={`${unreadNotifications} por ler`}>{unreadNotifications > 99 ? "99+" : unreadNotifications}</b> : null}
              </Link>
            );
          })}
        </div>
      ))}
    </nav>
  );
}
