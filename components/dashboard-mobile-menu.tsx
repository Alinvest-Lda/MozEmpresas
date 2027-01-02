"use client";

import { useEffect, useRef, useState } from "react";
import { usePathname } from "next/navigation";
import { AccountFoot } from "@/components/account-foot";
import { DashboardSidebarNav } from "@/components/dashboard-sidebar-nav";
import { NavIcon } from "@/components/nav-icon";
import type { WorkspaceNavAccess } from "@/lib/navigation/dashboard";

export function DashboardMobileMenu({ unreadNotifications = 0, accountName, accountDetail, platformAccess, canViewPlatformDashboard, canViewPartners, canManagePartners, canManageCommercial }: WorkspaceNavAccess & { unreadNotifications?: number; accountName: string; accountDetail?: string }) {
  const pathname = usePathname() || "/dashboard";
  const [open, setOpen] = useState(false);
  const closeRef = useRef<HTMLButtonElement>(null);
  const triggerRef = useRef<HTMLButtonElement>(null);

  useEffect(() => { setOpen(false); }, [pathname]);

  useEffect(() => {
    if (!open) return;
    const trigger = triggerRef.current;
    const onKey = (event: KeyboardEvent) => { if (event.key === "Escape") setOpen(false); };
    document.body.style.overflow = "hidden";
    document.addEventListener("keydown", onKey);
    closeRef.current?.focus();
    return () => { document.body.style.overflow = ""; document.removeEventListener("keydown", onKey); trigger?.focus(); };
  }, [open]);

  return (
    <>
      <button ref={triggerRef} type="button" className="dashboard-mobile-trigger" aria-label="Abrir menu" aria-expanded={open} aria-controls="dashboard-mobile-menu" onClick={() => setOpen(true)}><NavIcon name="menu" /></button>
      {open ? <div className="dashboard-mobile-backdrop" aria-hidden="true" onClick={() => setOpen(false)} /> : null}
      <aside id="dashboard-mobile-menu" className={"dashboard-mobile-menu" + (open ? " open" : "")} inert={!open}>
        <div className="dashboard-mobile-menu-head">
          <span className="brand">Moz<span>Empresas</span></span>
          <button ref={closeRef} type="button" className="dashboard-mobile-close" aria-label="Fechar menu" onClick={() => setOpen(false)}><NavIcon name="close" /></button>
        </div>
        <DashboardSidebarNav label="Navegação móvel da área privada" onNavigate={() => setOpen(false)} unreadNotifications={unreadNotifications} platformAccess={platformAccess} canViewPlatformDashboard={canViewPlatformDashboard} canViewPartners={canViewPartners} canManagePartners={canManagePartners} canManageCommercial={canManageCommercial} />
        <AccountFoot name={accountName} detail={accountDetail} />
      </aside>
    </>
  );
}
