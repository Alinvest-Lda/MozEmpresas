export const dynamic="force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getManagedBusinessIds } from "@/lib/businesses/permissions";
import { saveProfessionalProfile,requestProfessionalConnection,respondProfessionalConnection,cancelProfessionalConnection,saveProfessionalContactNote } from "@/lib/network/actions";
import styles from "./rede.module.css";

type SearchResult={user_id:string;full_name:string|null;location:string|null;bio:string|null;headline:string|null;about:string|null;skills:string[];experience_summary:string|null;business_id:string|null;business_name:string|null;visibility:string;connection_status:string|null;connection_id:string|null};
type Connection={id:string;requester_id:string;recipient_id:string;status:string;message:string|null;created_at:string};
type ContactDirectoryEntry={user_id:string;full_name:string|null;headline:string|null;location:string|null};

export default async function ProfessionalNetworkPage({searchParams}:{searchParams:Promise<{q?:string;tab?:string;saved?:string;sent?:string;updated?:string;savedNote?:string;error?:string}>}){
 const params=await searchParams; const q=(params.q||"").trim().slice(0,100);
 const tab=["network","incoming","outgoing"].includes(params.tab||"")?params.tab!:"network";
 const supabase=await createClient(); const {data:{user}}=await supabase.auth.getUser(); if(!user) redirect("/login");
 const managedBusinessIds=await getManagedBusinessIds(supabase,user.id);
 const {data:memberships}=await supabase.from("business_members").select("business_id").eq("user_id",user.id);
 const businessIds=[...new Set([...managedBusinessIds,...(memberships??[]).map(row=>row.business_id)])];
 const [{data:myProfessional},{data:businesses},{data:searchResults},{data:connections},{data:notes}] = await Promise.all([
  supabase.from("professional_profiles").select("headline,about,skills,experience_summary,business_id,visibility,allow_connection_requests").eq("user_id",user.id).maybeSingle(),
  businessIds.length?supabase.from("businesses").select("id,name").in("id",businessIds).eq("is_public",true).is("archived_at",null).order("name"):Promise.resolve({data:[]}),
  supabase.rpc("search_professional_network_f377",{p_query:q||null,p_limit:30}),
  supabase.from("professional_connections").select("id,requester_id,recipient_id,status,message,created_at").or("requester_id.eq."+user.id+",recipient_id.eq."+user.id).order("created_at",{ascending:false}).limit(100),
  supabase.from("professional_contact_notes").select("contact_user_id,note").eq("owner_id",user.id),
 ]);
 const resultRows=(searchResults??[]) as SearchResult[]; const connectionRows=(connections??[]) as Connection[];
 const incoming=connectionRows.filter(c=>c.recipient_id===user.id&&c.status==="PENDING");
 const outgoing=connectionRows.filter(c=>c.requester_id===user.id&&c.status==="PENDING");
 const accepted=connectionRows.filter(c=>c.status==="ACCEPTED");
 const contactIds=accepted.map(c=>c.requester_id===user.id?c.recipient_id:c.requester_id);
 const participantIds=[...new Set([...incoming.map(c=>c.requester_id),...outgoing.map(c=>c.recipient_id),...contactIds])];
 const {data:contactProfiles}=participantIds.length?await supabase.rpc("professional_connection_directory_f377",{p_user_ids:participantIds}):{data:[]};
 const directoryRows=(contactProfiles??[]) as ContactDirectoryEntry[];
  const contactMap=new Map(((contactProfiles??[]) as ContactDirectoryEntry[]).map((p:ContactDirectoryEntry)=>[p.user_id,p] as const));
 const noteMap=new Map((notes??[]).map(n=>[n.contact_user_id,n.note] as const));
 const displayError=params.error==="profile"?"Verifique os campos do perfil.":params.error==="profile-save"?"Não foi possível guardar o perfil. Confirme a associação à empresa.":params.error==="request"?"Não foi possível enviar o pedido. Pode já existir uma relação ou o perfil não aceitar pedidos.":params.error==="response"?"Não foi possível actualizar o pedido.":params.error==="cancel"?"Não foi possível cancelar o pedido.":params.error==="note"?"Não foi possível guardar a nota.":null;
 return <main className="dashboard-main"><div className="dashboard-content">
  <header className={styles.hero}><div><span className="eyebrow">Rede profissional e empresarial</span><h1>Rede MozEmpresas</h1><p>Descubra profissionais, estabeleça relações de confiança e organize os seus contactos de negócio.</p></div><div className={styles.heroStats}><span><strong>{accepted.length}</strong> contactos</span><span><strong>{incoming.length}</strong> pedidos recebidos</span></div></header>
  {displayError&&<p className={styles.error} role="alert">{displayError}</p>}
  {params.saved==="1"&&<p className={styles.success} role="status">Perfil profissional actualizado.</p>}
  {params.sent==="1"&&<p className={styles.success} role="status">Pedido de ligação enviado.</p>}
  {params.updated==="1"&&<p className={styles.success} role="status">Relação actualizada.</p>}
  {params.savedNote==="1"&&<p className={styles.success} role="status">Nota de contacto guardada.</p>}
  <div className={styles.layout}>
   <section className={styles.mainColumn}>
    <section className={styles.panel}><div className={styles.panelHead}><span className="eyebrow">Descoberta</span><h2>Encontrar profissionais</h2><p>Pesquise por nome, função, competências ou organização.</p></div>
     <form action="/dashboard/rede" className={styles.search}><input name="q" defaultValue={q} placeholder="Ex.: contabilidade, procurement, Maputo..." aria-label="Pesquisar profissionais"/><button className="btn primary" type="submit">Pesquisar</button></form>
     <div className={styles.results}>{resultRows.length?resultRows.map(person=><article className={styles.person} key={person.user_id}><div className={styles.avatar}>{(person.full_name||"P").trim().slice(0,1).toUpperCase()}</div><div className={styles.personBody}><h3>{person.full_name||"Profissional"}</h3>{person.headline&&<strong>{person.headline}</strong>}<p>{[person.business_name,person.location].filter(Boolean).join(" · ")}</p>{person.about&&<p className={styles.bio}>{person.about}</p>}{person.skills?.length>0&&<div className={styles.skills}>{person.skills.slice(0,6).map(skill=><span key={skill}>{skill}</span>)}</div>}</div><div className={styles.personAction}>{person.connection_status==="ACCEPTED"?<span className={styles.connected}>Ligado</span>:person.connection_status==="PENDING"?<span className={styles.pending}>Pedido pendente</span>:<form action={requestProfessionalConnection}><input type="hidden" name="recipientId" value={person.user_id}/><input className={styles.connectionMessage} name="message" maxLength={500} placeholder="Mensagem opcional"/><button className="btn" type="submit">Ligar-se</button></form>}</div></article>):<p className={styles.empty}>Não foram encontrados profissionais com perfil público correspondente. Convide os seus contactos a completar o perfil profissional.</p>}</div>
    </section>
    <section className={styles.panel}><div className={styles.panelHead}><span className="eyebrow">A sua rede</span><h2>Gestão de contactos</h2><p>Os contactos ligados ficam organizados numa lista privada, com notas visíveis apenas por si.</p></div>
     <nav className={styles.tabs}><Link className={tab==="network"?styles.activeTab:""} href="/dashboard/rede?tab=network">Contactos ({accepted.length})</Link><Link className={tab==="incoming"?styles.activeTab:""} href="/dashboard/rede?tab=incoming">Recebidos ({incoming.length})</Link><Link className={tab==="outgoing"?styles.activeTab:""} href="/dashboard/rede?tab=outgoing">Enviados ({outgoing.length})</Link></nav>
     {tab==="incoming"&&<div className={styles.connectionList}>{incoming.length?incoming.map(c=><article className={styles.connection} key={c.id}><div><strong>{directoryRows.find((p)=>p.user_id===c.requester_id)?.full_name||"Profissional"}</strong><p>{c.message||"Pretende estabelecer uma ligação profissional."}</p></div><div className={styles.inlineActions}><form action={respondProfessionalConnection}><input type="hidden" name="connectionId" value={c.id}/><input type="hidden" name="decision" value="ACCEPTED"/><button className="btn primary" type="submit">Aceitar</button></form><form action={respondProfessionalConnection}><input type="hidden" name="connectionId" value={c.id}/><input type="hidden" name="decision" value="DECLINED"/><button className="btn" type="submit">Recusar</button></form></div></article>):<p className={styles.empty}>Não tem pedidos de ligação por responder.</p>}</div>}
     {tab==="outgoing"&&<div className={styles.connectionList}>{outgoing.length?outgoing.map(c=><article className={styles.connection} key={c.id}><div><strong>{directoryRows.find((p)=>p.user_id===c.recipient_id)?.full_name||"Profissional"}</strong><p>{c.message||"Pedido enviado; aguarda resposta."}</p></div><form action={cancelProfessionalConnection}><input type="hidden" name="connectionId" value={c.id}/><button className="btn" type="submit">Cancelar pedido</button></form></article>):<p className={styles.empty}>Não tem pedidos enviados pendentes.</p>}</div>}
     {tab==="network"&&<div className={styles.connectionList}>{accepted.length?accepted.map(c=>{const id=c.requester_id===user.id?c.recipient_id:c.requester_id;const p=contactMap.get(id);return <article className={styles.connection} key={c.id}><div className={styles.contactIdentity}><div className={styles.avatar}>{(p?.full_name||"P").slice(0,1).toUpperCase()}</div><div><strong>{p?.full_name||"Profissional"}</strong><p>{[p?.headline,p?.location].filter(Boolean).join(" · ")}</p></div></div><form action={saveProfessionalContactNote} className={styles.noteForm}><input type="hidden" name="contactId" value={id}/><textarea name="note" defaultValue={noteMap.get(id)||""} placeholder="Nota privada: contexto, reunião, próximo passo..." maxLength={2000} rows={2}/><button className="btn" type="submit">Guardar nota</button></form></article>}):<p className={styles.empty}>A sua rede ainda está vazia. Pesquise profissionais e envie pedidos de ligação.</p>}</div>}
    </section>
   </section>
   <aside className={styles.sideColumn}>
    <section className={styles.panel}><div className={styles.panelHead}><span className="eyebrow">Identidade profissional</span><h2>O seu perfil</h2><p>Construa uma presença profissional pesquisável e controle quem pode ver os seus dados.</p></div>
     <form action={saveProfessionalProfile} className={styles.profileForm}>
      <label>Função ou título profissional<input name="headline" defaultValue={myProfessional?.headline||""} maxLength={160} placeholder="Ex.: Directora Financeira"/></label>
      <label>Apresentação profissional<textarea name="about" defaultValue={myProfessional?.about||""} rows={4} maxLength={2000} placeholder="Experiência, áreas de actuação e interesses profissionais"/></label>
      <label>Competências (separadas por vírgulas)<input name="skills" defaultValue={(myProfessional?.skills||[]).join(", ")} placeholder="Finanças, RH, procurement"/></label>
      <label>Experiência profissional<textarea name="experience" defaultValue={myProfessional?.experience_summary||""} rows={3} maxLength={2000}/></label>
      <label>Associar à empresa<select name="businessId" defaultValue={myProfessional?.business_id||""}><option value="">Sem associação pública</option>{(businesses??[]).map(b=><option key={b.id} value={b.id}>{b.name}</option>)}</select></label>
      <label>Visibilidade<select name="visibility" defaultValue={myProfessional?.visibility||"PUBLIC"}><option value="PUBLIC">Visível a utilizadores autenticados</option><option value="NETWORK">Apenas contactos ligados</option><option value="PRIVATE">Privado — não aparece na pesquisa</option></select></label>
      <label>Pedidos de ligação<select name="allowRequests" defaultValue={myProfessional?.allow_connection_requests===false?"false":"true"}><option value="true">Permitir pedidos</option><option value="false">Não permitir pedidos</option></select></label>
      <button className="btn primary full" type="submit">Guardar perfil profissional</button>
     </form>
    </section>
    <section className={styles.businessPanel}><span className="eyebrow">Também no directório</span><h3>Encontre organizações</h3><p>Descubra empresas e potenciais parceiros no directório empresarial.</p><Link className="btn full" href="/empresas">Explorar empresas</Link></section>
   </aside>
  </div>
 </div></main>;
}
