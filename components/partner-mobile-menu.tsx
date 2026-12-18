"use client";
import { useEffect,useRef,useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { signOut } from "@/lib/auth/actions";

export const partnerNavGroups=[
  {label:"Área",links:[["/parceiro","Visão geral"]]},
  {label:"Publicar",links:[["/parceiro/oportunidades","Oportunidades publicadas"],["/parceiro/oportunidades/nova","Nova publicação"]]},
  {label:"Posicionar",links:[["/parceiro/publicidade","Publicidade e campanhas"]]},
  {label:"Compreender",links:[["/parceiro/inteligencia","Indicadores da actividade"],["/parceiro/resultados","Actividade e histórico"]]},
  {label:"Contratar",links:[["/parceiro/servicos","Serviços e estudos"]]},
  {label:"Organização",links:[["/parceiro/conta","Conta e segurança"],["/parceiro/documentos","Documentos institucionais"]]}
] as const;

export function PartnerMobileMenu(){
  const pathname=usePathname()||"/parceiro";
  const [open,setOpen]=useState(false);
  const triggerRef=useRef<HTMLButtonElement>(null);
  const panelRef=useRef<HTMLElement>(null);
  useEffect(()=>setOpen(false),[pathname]);
  useEffect(()=>{document.body.style.overflow=open?"hidden":"";return()=>{document.body.style.overflow=""}},[open]);
  useEffect(()=>{
    if(!open)return;
    const panel=panelRef.current;
    const focusable=()=>Array.from(panel?.querySelectorAll<HTMLElement>('a[href],button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),[tabindex]:not([tabindex="-1"])')??[])
      .filter(element=>!element.hasAttribute("disabled")&&element.getAttribute("aria-hidden")!=="true");
    focusable()[0]?.focus();
    const handleKeyDown=(event:KeyboardEvent)=>{
      if(event.key==="Escape"){event.preventDefault();setOpen(false);return;}
      if(event.key!=="Tab")return;
      const items=focusable();
      if(!items.length){event.preventDefault();panel?.focus();return;}
      const first=items[0],last=items[items.length-1];
      if(event.shiftKey&&document.activeElement===first){event.preventDefault();last.focus();}
      else if(!event.shiftKey&&document.activeElement===last){event.preventDefault();first.focus();}
    };
    document.addEventListener("keydown",handleKeyDown);
    return ()=>{
      document.removeEventListener("keydown",handleKeyDown);
      triggerRef.current?.focus();
    };
  },[open]);

  const active=(h:string)=>{if(h==="/parceiro")return pathname===h;if(h==="/parceiro/oportunidades")return pathname===h||pathname.startsWith(h+"/")&&!pathname.startsWith(h+"/nova");return pathname===h||pathname.startsWith(h+"/")};
  return <>
    <button ref={triggerRef} className={"partner-mobile-trigger"+(open?" open":"")} type="button" onClick={()=>setOpen(v=>!v)} aria-label={open?"Fechar menu":"Abrir menu"} aria-expanded={open} aria-controls="partner-mobile-menu"><span/><span/><span/></button>
    {open&&<button type="button" className="partner-mobile-backdrop" onClick={()=>setOpen(false)} aria-label="Fechar menu"/>}
    <aside ref={panelRef} id="partner-mobile-menu" className={"partner-mobile-panel"+(open?" open":"")} aria-label="Menu do parceiro" role="dialog" aria-modal="true" aria-hidden={!open} inert={!open}>
      <div className="partner-mobile-head"><div><small>MOZEMPRESAS</small><b>ÁREA DE PARCEIROS</b></div><button type="button" onClick={()=>setOpen(false)} aria-label="Fechar">×</button></div>
      <nav>{partnerNavGroups.map(g=><div key={g.label}><span>{g.label}</span>{g.links.map(([h,l])=><Link key={h} href={h} className={active(h)?"active":""}><i aria-hidden="true"/><span>{l}</span></Link>)}</div>)}</nav>
      <div className="partner-mobile-foot"><form action={signOut}><button type="submit">Terminar sessão</button></form></div>
    </aside>
  </>;
}
