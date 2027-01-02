export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getManagedBusinessIds } from "@/lib/businesses/permissions";
import { createBusinessContact, updateBusinessContact, updateBusinessContactStatus, addBusinessContactInteraction } from "@/lib/network/business-relation-actions";
import { readableHistory, relationState, relationStates } from "@/lib/network/relation-states";
import styles from "./relacoes.module.css";

const kinds: Record<string, string> = { CALL: "Chamada", EMAIL: "Email", MEETING: "Reunião", MESSAGE: "Mensagem", NOTE: "Nota", STATUS_CHANGE: "Estado" };
const dateTime = (value: string) => new Date(value).toLocaleString("pt-MZ", { timeZone: "Africa/Maputo" });

export default async function BusinessContactsPage({ searchParams }: { searchParams: Promise<{ business?: string; error?: string; saved?: string; updated?: string; logged?: string }> }) {
  const params = await searchParams;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const ids = await getManagedBusinessIds(supabase, user.id);
  if (!ids.length) return <main className="dashboard-main"><div className="dashboard-content"><h1>Relações da empresa</h1><p>Disponível para quem gere uma empresa activa. As suas ligações pessoais estão na rede.</p><Link className="btn" href="/dashboard/rede">Abrir a rede</Link></div></main>;

  const [{ data: businesses }, { data: members }] = await Promise.all([
    supabase.from("businesses").select("id,name").in("id", ids).order("name"),
    supabase.from("business_members").select("business_id,user_id,role,profiles(full_name)").in("business_id", ids),
  ]);
  const businessId = ids.includes(params.business || "") ? params.business! : ids[0];
  const [{ data: contacts }, { data: history }] = await Promise.all([
    supabase.from("business_contacts").select("id,full_name,organization,position,email,phone,source,status,assigned_to,notes,updated_at").eq("business_id", businessId).order("updated_at", { ascending: false }).limit(200),
    supabase.from("business_contact_interactions").select("id,contact_id,interaction_type,summary,next_action_at,created_at").eq("business_id", businessId).order("created_at", { ascending: false }).limit(300),
  ]);
  const people = (members || []).filter((member) => member.business_id === businessId);
  const contactRows = contacts || [];
  const historyRows = history || [];
  const contactsById = new Map(contactRows.map((contact) => [contact.id, contact]));
  const followUps = historyRows.filter((event) => Boolean(event.next_action_at) && contactsById.has(event.contact_id))
    .sort((a, b) => String(a.next_action_at).localeCompare(String(b.next_action_at)));
  const now = Date.now();
  const error = params.error === "access" ? "Sem permissões para esta operação."
    : params.error === "input" ? "Verifique os campos obrigatórios e os formatos indicados."
    : params.error === "save" ? "Não foi possível guardar. Verifique se o email já existe nesta empresa."
    : params.error === "status" ? "Não foi possível actualizar o estado do contacto."
    : params.error === "interaction" ? "Não foi possível registar a interacção ou a próxima acção."
    : params.error ? "Não foi possível concluir a operação." : null;

  return <main className="dashboard-main"><div className="dashboard-content">
    <header className="dashboard-topbar"><div><span className="dashboard-kicker">Rede profissional</span><h1>Relações da empresa</h1><p>Pessoas com quem a empresa trabalha, com responsável, histórico e próximas acções. Só a equipa da empresa vê estes registos.</p></div>
      <form className="topbar-form"><select name="business" defaultValue={businessId} aria-label="Empresa">{(businesses || []).map((business) => <option key={business.id} value={business.id}>{business.name}</option>)}</select><button className="btn" type="submit">Abrir</button></form>
    </header>
    {error && <p className={styles.error} role="alert">{error}</p>}
    {(params.saved || params.updated || params.logged) && <p className={styles.success} role="status">Alteração guardada.</p>}

    <section className={styles.panel}><h2>Adicionar pessoa</h2><form action={createBusinessContact} className={styles.form}>
      <input type="hidden" name="businessId" value={businessId}/>
      <label>Nome completo *<input name="fullName" required maxLength={160}/></label><label>Organização<input name="organization" maxLength={160}/></label><label>Função<input name="position" maxLength={160}/></label>
      <label>Email<input name="email" type="email" maxLength={254}/></label><label>Telefone<input name="phone" maxLength={40}/></label><label>Origem<input name="source" maxLength={120} placeholder="Feira, referência, pesquisa"/></label>
      <label>Responsável<select name="assignedTo"><option value="">Por atribuir</option>{people.map((member) => <option key={member.user_id} value={member.user_id}>{(member.profiles as any)?.full_name || member.role}</option>)}</select></label>
      <label className={styles.wide}>Notas iniciais<textarea name="notes" rows={2} maxLength={4000}/></label><div className={styles.wide}><button className="btn primary" type="submit">Guardar</button></div>
    </form></section>

    <section className={styles.panel}><div className={styles.panelTitle}><h2>Próximas acções</h2><span>{followUps.length} lembretes · {historyRows.length === 300 ? "histórico limitado à vista" : "histórico consultado"}</span></div>
      {!followUps.length ? <p className={styles.empty}>Ainda não existem próximas acções agendadas. Registe uma chamada, reunião ou outro contacto com uma data de seguimento.</p> : <div className={styles.followUps}>
        {followUps.map((event) => { const contact = contactsById.get(event.contact_id)!; const overdue = new Date(event.next_action_at!).getTime() < now;
          return <article className={styles.followUp} key={event.id}><div><strong>{contact.full_name}</strong><p>{event.summary}</p><small>{kinds[event.interaction_type] || event.interaction_type} · {dateTime(event.next_action_at!)}</small></div>
            <div><span className={overdue ? styles.overdue : styles.due}>{overdue ? "Em atraso" : "Agendada"}</span><a href={"#contact-" + contact.id}>Abrir contacto →</a></div></article>;
        })}
      </div>}
    </section>

    <section className={styles.panel}><div className={styles.panelTitle}><h2>Pessoas e organizações</h2><span>{contactRows.length} registos · limite 200 por vista</span></div>
      {!contactRows.length ? <p className={styles.empty}>Ainda não existem contactos nesta empresa.</p> : contactRows.map((contact) => {
        const assigned = people.find((member) => member.user_id === contact.assigned_to);
        const contactHistory = historyRows.filter((event) => event.contact_id === contact.id).slice(0, 4);
        return <article className={styles.contact} id={"contact-" + contact.id} key={contact.id}>
          <div><h3>{contact.full_name}</h3><p>{[contact.position, contact.organization].filter(Boolean).join(" · ")}</p><p>{[contact.email, contact.phone].filter(Boolean).join(" · ")}</p>
            <small>{contact.source || "Origem não indicada"} · {relationStates[relationState(contact.status)]} · Responsável: {(assigned?.profiles as any)?.full_name || assigned?.role || "Por atribuir"} · Actualizado {new Date(contact.updated_at).toLocaleDateString("pt-MZ", { timeZone: "Africa/Maputo" })}</small>
            <details className={styles.edit}><summary>Editar dados e responsável</summary><form action={updateBusinessContact} className={styles.form}>
              <input type="hidden" name="contactId" value={contact.id}/><input type="hidden" name="businessId" value={businessId}/>
              <label>Nome completo *<input name="fullName" required maxLength={160} defaultValue={contact.full_name}/></label><label>Organização<input name="organization" maxLength={160} defaultValue={contact.organization || ""}/></label><label>Função<input name="position" maxLength={160} defaultValue={contact.position || ""}/></label>
              <label>Email<input name="email" type="email" maxLength={254} defaultValue={contact.email || ""}/></label><label>Telefone<input name="phone" maxLength={40} defaultValue={contact.phone || ""}/></label><label>Origem<input name="source" maxLength={120} defaultValue={contact.source || ""}/></label>
              <label>Responsável<select name="assignedTo" defaultValue={contact.assigned_to || ""}><option value="">Por atribuir</option>{people.map((member) => <option key={member.user_id} value={member.user_id}>{(member.profiles as any)?.full_name || member.role}</option>)}</select></label>
              <label className={styles.wide}>Notas<textarea name="notes" rows={2} maxLength={4000} defaultValue={contact.notes || ""}/></label><div className={styles.wide}><button className="btn primary" type="submit">Guardar alterações</button></div>
            </form></details>
          </div>
          <div className={styles.manage}>
            <form action={updateBusinessContactStatus}><input type="hidden" name="contactId" value={contact.id}/><select name="status" defaultValue={relationState(contact.status)} aria-label={"Estado de " + contact.full_name}>{Object.entries(relationStates).map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select><button className="btn" type="submit">Actualizar estado</button></form>
            <form action={addBusinessContactInteraction} className={styles.log}><input type="hidden" name="contactId" value={contact.id}/>
              <select name="interactionType" defaultValue="NOTE" aria-label="Tipo de interacção">{Object.entries(kinds).filter(([value]) => value !== "STATUS_CHANGE").map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select>
              <input name="summary" required maxLength={2000} placeholder="Registar interacção" aria-label="Resumo da interacção"/>
              <label>Próxima acção<input type="datetime-local" name="nextActionAt" step={60}/></label><button className="btn" type="submit">Registar</button>
            </form>
          </div>
          <div className={styles.history}>{contactHistory.map((event) => <p key={event.id}><strong>{kinds[event.interaction_type] || event.interaction_type}:</strong> {event.interaction_type === "STATUS_CHANGE" ? readableHistory(event.summary) : event.summary}{event.next_action_at ? <><br/><small>Próxima acção: {dateTime(event.next_action_at)}</small></> : null} <small>{dateTime(event.created_at)}</small></p>)}</div>
        </article>;
      })}
    </section>
  </div></main>;
}
