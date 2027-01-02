"use client";
import {useEffect,useState,type ReactNode} from "react";
import Link from "next/link";
import {usePathname} from "next/navigation";
import {AccountFoot} from "@/components/account-foot";
import {NavIcon} from "@/components/nav-icon";
import type {PlatformPermission} from "@/lib/auth/platform-permissions";

type NavLink={label:string;href:string;permission?:PlatformPermission};
// A link without a permission is reserved for the Super Admin.
const groups:{label:string;links:NavLink[]}[]=[
  {label:"Hoje",links:[{label:"Visão geral",href:"/dashboard/admin",permission:"platform.dashboard.view"}]},
  {label:"Moderação",links:[{label:"Empresas",href:"/dashboard/admin/empresas",permission:"businesses.view"},{label:"Ofertas",href:"/dashboard/admin/ofertas",permission:"listings.view"},{label:"Oportunidades",href:"/dashboard/admin/oportunidades",permission:"opportunities.view"},{label:"Avaliações",href:"/dashboard/admin/avaliacoes",permission:"content.manage"}]},
  {label:"Pedidos",links:[{label:"Verificação e dossiers",href:"/dashboard/admin/confianca",permission:"trust.review"},{label:"Atendimentos",href:"/dashboard/admin/suporte",permission:"support.manage"},{label:"Mensagens de contacto",href:"/dashboard/admin/contactos",permission:"support.manage"},{label:"Publicidade",href:"/dashboard/admin/publicidade"},{label:"Créditos",href:"/dashboard/admin/monetizacao/creditos"}]},
  {label:"Conteúdo",links:[{label:"Repositório",href:"/dashboard/admin/repositorio",permission:"content.manage"},{label:"Categorias",href:"/dashboard/admin/categorias",permission:"businesses.manage"}]},
  {label:"Comércio",links:[{label:"Catálogo e preços",href:"/dashboard/admin/catalogo",permission:"commercial.manage"},{label:"Serviços recorrentes",href:"/dashboard/admin/monetizacao/recorrentes",permission:"commercial.manage"},{label:"Facturas e exportação",href:"/dashboard/admin/monetizacao/documentos",permission:"commercial.manage"},{label:"Monetização",href:"/dashboard/admin/monetizacao"}]},
  {label:"Parceiros",links:[{label:"Gestão institucional",href:"/dashboard/admin/parceiros/gestao",permission:"partners.view"},{label:"Controlo de parceiros",href:"/dashboard/admin/parceiros/controlo",permission:"partners.manage"},{label:"Conciliação de parceiros",href:"/dashboard/admin/parceiros/reconciliacao",permission:"commercial.manage"}]},
  {label:"Sistema",links:[{label:"Utilizadores",href:"/dashboard/admin/usuarios"},{label:"API M-Pesa",href:"/dashboard/admin/configuracoes/mpesa"},{label:"Notificações",href:"/dashboard/admin/notificacoes"},{label:"Falhas de notificações",href:"/dashboard/admin/notificacoes-falhadas"},{label:"Armazenamento",href:"/dashboard/admin/armazenamento"},{label:"Biblioteca visual",href:"/dashboard/admin/design-system"}]},
];

export function AdminShell({children,isSuperAdmin,permissions,accountName,accountDetail}:{children:ReactNode;isSuperAdmin:boolean;accountName:string;accountDetail?:string;permissions:readonly PlatformPermission[]}){
  const visibleGroups=groups.map(group=>({...group,links:group.links.filter(link=>isSuperAdmin||(link.permission&&permissions.includes(link.permission)))})).filter(group=>group.links.length>0);
  const pathname=usePathname();
  const [mobileOpen,setMobileOpen]=useState(false);
  // On short screens the current page may sit below the fold of the navigation.
  useEffect(()=>{document.querySelector(".admin-sidebar .dashboard-nav-link.active")?.scrollIntoView({block:"nearest"});},[pathname]);
  useEffect(()=>{
    if(!mobileOpen)return;
    const onKey=(event:KeyboardEvent)=>{if(event.key==="Escape")setMobileOpen(false);};
    document.addEventListener("keydown",onKey);
    return()=>document.removeEventListener("keydown",onKey);
  },[mobileOpen]);
  const activeHref=groups.flatMap(group=>group.links)
    .filter(link=>pathname===link.href||pathname.startsWith(`${link.href}/`))
    .sort((a,b)=>b.href.length-a.href.length)[0]?.href;

  return <div className="admin-shell">
    <a className="admin-skip-link" href="#admin-main-content">Saltar para o conteúdo</a>
    <header className="admin-topbar">
      <button className="admin-menu-button" type="button" aria-label={mobileOpen?"Fechar navegação":"Abrir navegação"} aria-expanded={mobileOpen} aria-controls="admin-navigation" onClick={()=>setMobileOpen(value=>!value)}><NavIcon name={mobileOpen?"close":"menu"}/></button>
      <Link href="/dashboard/admin" className="admin-brand"><span className="brand">Moz<span>Empresas</span></span><small>{isSuperAdmin?"Administração global":"Operação interna"}</small></Link>
      <div className="admin-topbar-right"><span className="admin-environment"><i/>Produção</span>{isSuperAdmin?null:<Link className="btn" href="/dashboard">Área pessoal</Link>}</div>
    </header>
    <div className="admin-frame">
      <aside id="admin-navigation" className={`admin-sidebar ${mobileOpen?"admin-sidebar-open":""}`}>
        <nav className="dashboard-sidebar-nav" aria-label="Navegação da administração">
          {visibleGroups.map(group=><div className="dashboard-nav-group" key={group.label}>
            <span>{group.label}</span>
            {group.links.map(link=>{
              const active=activeHref===link.href;
              return <Link key={link.href} href={link.href} onClick={()=>setMobileOpen(false)} aria-current={active?"page":undefined} className={active?"dashboard-nav-link active":"dashboard-nav-link"}><NavIcon href={link.href}/><span>{link.label}</span></Link>;
            })}
          </div>)}
        </nav>
        <AccountFoot name={accountName} detail={accountDetail}/>
      </aside>
      {mobileOpen?<button type="button" aria-label="Fechar navegação" className="admin-scrim" onClick={()=>setMobileOpen(false)}/>:null}
      <div className="admin-content" id="admin-main-content" tabIndex={-1}>{children}</div>
    </div>
  </div>;
}
