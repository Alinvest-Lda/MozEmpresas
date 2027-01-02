"use client";

import { NavIcon } from "@/components/nav-icon";
import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { usePathname } from "next/navigation";
import { createClient } from "@/lib/supabase/client";

const publicLinks = [
  ["/empresas", "Empresas"],
  ["/marketplace", "Produtos e serviços"],
  ["/oportunidades", "Oportunidades"],
  ["/profissionais", "Profissionais"],
  ["/parceiros", "Parceiros"],
  ["/contactos", "Contactos"],
] as const;

const appLinks = [
  ["/dashboard", "Painel"],
  ["/empresas", "Empresas"],
  ["/marketplace", "Produtos e serviços"],
  ["/oportunidades", "Oportunidades"],
  ["/profissionais", "Profissionais"],
  ["/dashboard/rede", "Rede"],
] as const;

export function Header({ initialSignedIn = false }: { initialSignedIn?: boolean }) {
  const pathname = usePathname();
  const [open, setOpen] = useState(false);
  const [signedIn, setSignedIn] = useState(initialSignedIn);
  const menuRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    let subscription: { unsubscribe: () => void } | null = null;
    let active = true;
    try {
      const supabase = createClient();
      supabase.auth.getSession().then(({ data }) => { if (active) setSignedIn(Boolean(data.session)); }).catch(() => { if (active) setSignedIn(false); });
      const result = supabase.auth.onAuthStateChange((_event, session) => { if (active) setSignedIn(Boolean(session)); });
      subscription = result.data.subscription;
    } catch { setSignedIn(false); }
    return () => { active = false; subscription?.unsubscribe(); };
  }, []);

  useEffect(() => { setOpen(false); }, [pathname]);

  useEffect(() => {
    if (!open) return;
    const handleOutside = (event: PointerEvent) => { if (menuRef.current && !menuRef.current.contains(event.target as Node)) setOpen(false); };
    document.addEventListener("pointerdown", handleOutside);
    return () => document.removeEventListener("pointerdown", handleOutside);
  }, [open]);

  const insideApp = pathname === "/dashboard" || pathname.startsWith("/dashboard/");
  const links = signedIn ? appLinks : publicLinks;
  const searchActive = pathname === "/pesquisa";
  const panelHref = "/dashboard";
  const panelLabel = "Aceder ao painel";

  return (
    <header className={insideApp && signedIn ? "topbar topbar-app" : "topbar"}>
      <div className="container topbar-inner">
        <Link href={signedIn ? panelHref : "/"} className="brand" aria-label="MozEmpresas">Moz<span>Empresas</span></Link>
        <nav className="nav" aria-label={signedIn ? "Navegação do sistema" : "Navegação principal"}>
          {links.filter(([href]) => !(insideApp && signedIn) || !href.startsWith("/dashboard")).map(([href, label]) => {
            const active = pathname === href || pathname.startsWith(href + "/");
            return <Link key={href} href={href} className={active ? "active" : ""} aria-current={active ? "page" : undefined}>{label}</Link>;
          })}
        </nav>
        <div className="header-actions">
          <Link href="/pesquisa" className={"header-search-link" + (searchActive ? " active" : "")} aria-label="Pesquisar no MozEmpresas" title="Pesquisar no MozEmpresas"><NavIcon name="search" /><span>Pesquisar</span></Link>
          {!signedIn ? (
            <><Link className="btn ghost desktop-only" href="/login">Entrar</Link><Link className="btn primary desktop-register" href="/registo">Criar conta</Link></>
          ) : (insideApp ? null : <div className="header-account-actions"><Link className="btn primary header-panel-btn" href={panelHref}>{panelLabel}</Link></div>)}
          {(!insideApp || !signedIn) && (
            <div className="mobile-menu" ref={menuRef}>
              <button type="button" className="mobile-menu-trigger" aria-expanded={open} aria-haspopup="true" onClick={() => setOpen((value) => !value)}>{open ? "Fechar" : "Menu"}</button>
              {open && <div className="mobile-menu-panel">
                {links.map(([href, label]) => {
                  const active = pathname === href || pathname.startsWith(href + "/");
                  return <Link key={href} href={href} onClick={() => setOpen(false)} className={active ? "active" : ""} aria-current={active ? "page" : undefined}>{label}</Link>;
                })}
                <Link href="/pesquisa" onClick={() => setOpen(false)} className={searchActive ? "active" : ""}>Pesquisar</Link>
                {signedIn ? <Link href={panelHref} onClick={() => setOpen(false)} className="mobile-menu-panel-btn">{panelLabel}</Link> : <><Link href="/login" onClick={() => setOpen(false)}>Entrar</Link><Link className="mobile-menu-register" href="/registo" onClick={() => setOpen(false)}>Criar conta</Link></>}
              </div>}
            </div>
          )}
        </div>
      </div>
    </header>
  );
}
