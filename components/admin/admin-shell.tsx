"use client";
import {useEffect,useState,type ReactNode} from "react";
import Link from "next/link";
import {usePathname} from "next/navigation";
import {signOut} from "@/lib/auth/actions";
import type {PlatformPermission} from "@/lib/auth/platform-permissions";

type NavLink={label:string;href:string;mark:string;permission?:PlatformPermission};
// A link without a permission is reserved for the Super Admin.
const groups:{label:string;links:NavLink[]}[]=[
  {label:"Hoje",links:[{label:"Visão geral",href:"/dashboard/admin",mark:"V",permission:"platform.dashboard.view"}]},
  {label:"Moderação",links:[{label:"Empresas",href:"/dashboard/admin/empresas",mark:"E",permission:"businesses.view"},{label:"Ofertas",href:"/dashboard/admin/ofertas",mark:"O",permission:"listings.view"},{label:"Oportunidades",href:"/dashboard/admin/oportunidades",mark:"P",permission:"opportunities.view"},{label:"Avaliações",href:"/dashboard/admin/avaliacoes",mark:"A",permission:"content.manage"}]},
  {label:"Pedidos",links:[{label:"Verificação e dossiers",href:"/dashboard/admin/confianca",mark:"V",permission:"trust.review"},{label:"Atendimentos",href:"/dashboard/admin/suporte",mark:"S",permission:"support.manage"},{label:"Mensagens de contacto",href:"/dashboard/admin/contactos",mark:"M",permission:"support.manage"},{label:"Publicidade",href:"/dashboard/admin/publicidade",mark:"A"},{label:"Créditos",href:"/dashboard/admin/monetizacao/creditos",mark:"C"}]},
  {label:"Conteúdo",links:[{label:"Repositório",href:"/dashboard/admin/repositorio",mark:"R",permission:"content.manage"},{label:"Categorias",href:"/dashboard/admin/categorias",mark:"C",permission:"businesses.manage"}]},
  {label:"Comércio",links:[{label:"Catálogo e preços",href:"/dashboard/admin/catalogo",mark:"T",permission:"commercial.manage"},{label:"Serviços recorrentes",href:"/dashboard/admin/monetizacao/recorrentes",mark:"R",permission:"commercial.manage"},{label:"Facturas e exportação",href:"/dashboard/admin/monetizacao/documentos",mark:"F",permission:"commercial.manage"},{label:"Monetização",href:"/dashboard/admin/monetizacao",mark:"M"}]},
  {label:"Parceiros",links:[{label:"Gestão institucional",href:"/dashboard/admin/parceiros/gestao",mark:"G",permission:"partners.view"},{label:"Controlo de parceiros",href:"/dashboard/admin/parceiros/controlo",mark:"C",permission:"partners.manage"},{label:"Conciliação de parceiros",href:"/dashboard/admin/parceiros/reconciliacao",mark:"F",permission:"commercial.manage"}]},
  {label:"Sistema",links:[{label:"Utilizadores",href:"/dashboard/admin/usuarios",mark:"U"},{label:"API M-Pesa",href:"/dashboard/admin/configuracoes/mpesa",mark:"P"},{label:"Notificações",href:"/dashboard/admin/notificacoes",mark:"N"},{label:"Falhas de notificações",href:"/dashboard/admin/notificacoes-falhadas",mark:"F"},{label:"Armazenamento",href:"/dashboard/admin/armazenamento",mark:"A"},{label:"Biblioteca visual",href:"/dashboard/admin/design-system",mark:"D"}]},
];

export function AdminShell({children,isSuperAdmin,permissions}:{children:ReactNode;isSuperAdmin:boolean;permissions:readonly PlatformPermission[]}){
  const visibleGroups=groups.map(group=>({...group,links:group.links.filter(link=>isSuperAdmin||(link.permission&&permissions.includes(link.permission)))})).filter(group=>group.links.length>0);
  const pathname=usePathname();
  const [mobileOpen,setMobileOpen]=useState(false);
  // On short screens the current page may sit below the fold of the navigation.
  useEffect(()=>{document.querySelector(".admin-sidebar .admin-nav-active")?.scrollIntoView({block:"nearest"});},[pathname]);
  const activeHref=groups.flatMap(group=>group.links)
    .filter(link=>pathname===link.href||pathname.startsWith(`${link.href}/`))
    .sort((a,b)=>b.href.length-a.href.length)[0]?.href;

  return <div className="admin-shell">
    <a className="admin-skip-link" href="#admin-main-content">Saltar para o conteúdo</a>
    <header className="admin-topbar">
      <button className="admin-menu-button" type="button" aria-label={mobileOpen?"Fechar navegação":"Abrir navegação"} aria-expanded={mobileOpen} aria-controls="admin-navigation" onClick={()=>setMobileOpen(value=>!value)}>{mobileOpen?"×":"☰"}</button>
      <Link href="/dashboard/admin" className="admin-brand"><span>M</span><span>MozEmpresas<small>{isSuperAdmin?"Administração global":"Operação interna"}</small></span></Link>
      <div className="admin-topbar-right"><span className="admin-environment"><i/>Produção</span>{isSuperAdmin?null:<Link href="/dashboard">Área pessoal</Link>}<Link href="/dashboard/conta">Conta</Link></div>
    </header>
    <div className="admin-frame">
      <aside id="admin-navigation" className={`admin-sidebar ${mobileOpen?"admin-sidebar-open":""}`}>
        <nav aria-label="Navegação da administração">
          {visibleGroups.map(group=><section className="admin-nav-group" key={group.label}>
            <h2>{group.label}</h2>
            {group.links.map(link=>{
              const active=activeHref===link.href;
              return <Link key={link.href} href={link.href} onClick={()=>setMobileOpen(false)} aria-current={active?"page":undefined} className={active?"admin-nav-active":"admin-nav-link"}><span aria-hidden="true">{link.mark}</span>{link.label}</Link>;
            })}
          </section>)}
        </nav>
        <div className="admin-sidebar-foot"><form action={signOut}><button className="btn" type="submit">Sair</button></form><small>Plataforma · Moçambique</small></div>
      </aside>
      {mobileOpen?<button type="button" aria-label="Fechar navegação" className="admin-scrim" onClick={()=>setMobileOpen(false)}/>:null}
      <div className="admin-content" id="admin-main-content" tabIndex={-1}>{children}</div>
    </div>
  </div>;
}
