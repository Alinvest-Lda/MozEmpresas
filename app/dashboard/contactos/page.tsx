export const dynamic="force-dynamic";
import {redirect} from "next/navigation";
import {createClient} from "@/lib/supabase/server";
import {getManagedBusinessIds} from "@/lib/businesses/permissions";
import {createBusinessContact,updateBusinessContactStatus,addBusinessContactInteraction} from "@/lib/network/business-contact-actions";
import styles from "./contactos.module.css";
const stages:Record<string,string>={NEW:"Novo",CONTACTED:"Contactado",QUALIFIED:"Qualificado",PROPOSAL:"Proposta",WON:"Convertido",LOST:"Perdido"};
const kinds:Record<string,string>={CALL:"Chamada",EMAIL:"Email",MEETING:"Reunião",MESSAGE:"Mensagem",NOTE:"Nota",STATUS_CHANGE:"Estado"};
export default async function BusinessContactsPage({searchParams}:{searchParams:Promise<{business?:string;error?:string;saved?:string;updated?:string;logged?:string}>}){
 const p=await searchParams,s=await createClient(),{data:{user}}=await s.auth.getUser();if(!user)redirect("/login");
 const ids=await getManagedBusinessIds(s,user.id);if(!ids.length)return <main className="dashboard-main"><div className="dashboard-content"><h1>Contactos empresariais</h1><p>Disponível para utilizadores com permissões de gestão numa empresa activa.</p></div></main>;
 const [{data:businesses},{data:members}]=await Promise.all([s.from("businesses").select("id,name").in("id",ids).order("name"),s.from("business_members").select("business_id,user_id,role,profiles(full_name)").in("business_id",ids)]);
 const bid=ids.includes(p.business||"")?p.business!:ids[0];
 const [{data:contacts},{data:history}]=await Promise.all([s.from("business_contacts").select("id,full_name,organization,position,email,phone,source,status,assigned_to,updated_at").eq("business_id",bid).order("updated_at",{ascending:false}).limit(200),s.from("business_contact_interactions").select("id,contact_id,interaction_type,summary,created_at").eq("business_id",bid).order("created_at",{ascending:false}).limit(300)]);
 const people=(members||[]).filter(m=>m.business_id===bid);
 const err=p.error==="access"?"Sem permissões para esta operação.":p.error==="input"?"Verifique os campos obrigatórios.":p.error==="save"?"Não foi possível guardar. Verifique se o email já existe nesta empresa.":p.error?"Não foi possível concluir a operação.":null;
 return <main className="dashboard-main"><div className="dashboard-content">
 <header className={styles.header}><div><span className="eyebrow">CRM empresarial</span><h1>Contactos e relações comerciais</h1><p>Base partilhada pela equipa, com responsável, pipeline e histórico de interacções.</p></div><form><select name="business" defaultValue={bid} aria-label="Empresa">{(businesses||[]).map(b=><option key={b.id} value={b.id}>{b.name}</option>)}</select><button className="btn" type="submit">Abrir</button></form></header>
 {err&&<p className={styles.error} role="alert">{err}</p>}{(p.saved||p.updated||p.logged)&&<p className={styles.success} role="status">Alteração guardada.</p>}
 <section className={styles.panel}><h2>Adicionar contacto</h2><form action={createBusinessContact} className={styles.form}><input type="hidden" name="businessId" value={bid}/>
 <label>Nome completo *<input name="fullName" required maxLength={160}/></label><label>Organização<input name="organization" maxLength={160}/></label><label>Função<input name="position" maxLength={160}/></label><label>Email<input name="email" type="email" maxLength={254}/></label><label>Telefone<input name="phone" maxLength={40}/></label><label>Origem<input name="source" placeholder="Feira, referência, pesquisa"/></label>
 <label>Responsável<select name="assignedTo"><option value="">Por atribuir</option>{people.map(m=><option key={m.user_id} value={m.user_id}>{(m.profiles as any)?.full_name||m.role}</option>)}</select></label><label className={styles.wide}>Notas iniciais<textarea name="notes" rows={2} maxLength={4000}/></label><div className={styles.wide}><button className="btn primary" type="submit">Guardar contacto</button></div></form></section>
 <section className={styles.panel}><div className={styles.panelTitle}><h2>Pipeline de contactos</h2><span>{contacts?.length||0} registos · limite 200 por vista</span></div>
 {!contacts?.length?<p className={styles.empty}>Ainda não existem contactos nesta empresa.</p>:<div>{contacts.map(c=><article className={styles.contact} key={c.id}><div><h3>{c.full_name}</h3><p>{[c.position,c.organization].filter(Boolean).join(" · ")}</p><p>{[c.email,c.phone].filter(Boolean).join(" · ")}</p><small>{c.source||"Origem não indicada"} · {new Date(c.updated_at).toLocaleDateString("pt-MZ")}</small></div>
 <div className={styles.manage}><form action={updateBusinessContactStatus}><input type="hidden" name="contactId" value={c.id}/><select name="status" defaultValue={c.status}>{Object.entries(stages).map(([v,l])=><option key={v} value={v}>{l}</option>)}</select><button className="btn" type="submit">Actualizar</button></form>
 <form action={addBusinessContactInteraction} className={styles.log}><input type="hidden" name="contactId" value={c.id}/><select name="interactionType" defaultValue="NOTE">{Object.entries(kinds).filter(([v])=>v!=="STATUS_CHANGE").map(([v,l])=><option key={v} value={v}>{l}</option>)}</select><input name="summary" required maxLength={2000} placeholder="Registar interacção"/><button className="btn" type="submit">Registar</button></form></div>
 <div className={styles.history}>{(history||[]).filter(h=>h.contact_id===c.id).slice(0,4).map(h=><p key={h.id}><strong>{kinds[h.interaction_type]}:</strong> {h.summary} <small>{new Date(h.created_at).toLocaleString("pt-MZ")}</small></p>)}</div></article>)}</div>}</section>
 </div></main>;
}
