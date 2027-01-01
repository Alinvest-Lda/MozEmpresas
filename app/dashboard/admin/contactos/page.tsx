export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
import { isEmailConfigured } from "@/lib/email/resend";
import { replyToContactMessage, updateContactMessage } from "@/lib/support/contact-actions";
import styles from "@/components/operations.module.css";

const statusLabels: Record<string, string> = { NEW: "Nova", IN_PROGRESS: "Em tratamento", ANSWERED: "Respondida", ARCHIVED: "Arquivada" };
const eventLabels: Record<string, string> = { STATUS_CHANGED: "Estado alterado", NOTE: "Nota interna", REPLIED: "Resposta enviada por email" };
const messages: Record<string, string> = {
  success: "Mensagem actualizada.",
  replied: "Resposta enviada e registada.",
  unchanged: "A mensagem já se encontra nesse estado.",
  "email-config": "O envio de email ainda não está configurado. Use a ligação de email para responder e registe a nota.",
  "email-failed": "O email não foi aceite pelo serviço de envio. Nada foi registado; pode tentar novamente.",
  "email-unrecorded": "O email foi enviado, mas o registo falhou. Não repita o envio; registe uma nota com o conteúdo.",
  error: "Não foi possível concluir a operação. Verifique os dados e tente novamente.",
};
const pageSize = 30;
const dateLabel = (value: string) => new Date(value).toLocaleString("pt-MZ", { timeZone: "Africa/Maputo", dateStyle: "medium", timeStyle: "short" });

export default async function ContactInboxPage({ searchParams }: { searchParams?: Promise<{ estado?: string; mensagem?: string; pagina?: string; result?: string }> }) {
  const params = searchParams ? await searchParams : {};
  const { supabase, authorized } = await getPlatformPermissionContext("support.manage");
  if (!authorized) redirect("/dashboard/admin");
  const selected = /^[0-9a-f-]{36}$/i.test(params.mensagem ?? "") ? params.mensagem : undefined;
  const status = Object.hasOwn(statusLabels, params.estado ?? "") ? params.estado : undefined;
  const page = Math.max(1, Math.min(10000, Number.parseInt(params.pagina ?? "1", 10) || 1));

  let query = supabase.from("contact_messages").select("id,name,email,phone,subject,message,status,created_at", { count: "exact" }).order("created_at", { ascending: false });
  if (selected) query = query.eq("id", selected);
  else if (status) query = query.eq("status", status);
  else query = query.neq("status", "ARCHIVED");
  const { data, count, error } = await query.range((page - 1) * pageSize, page * pageSize - 1);
  const rows = data ?? [];
  const { data: events, error: eventsError } = rows.length
    ? await supabase.from("contact_message_events").select("id,message_id,event_type,old_status,new_status,body,actor_user_id,created_at").in("message_id", rows.map((row) => row.id)).order("created_at", { ascending: false })
    : { data: [], error: null };
  const actorIds = [...new Set((events ?? []).map((event) => event.actor_user_id).filter(Boolean))];
  const { data: actors } = actorIds.length ? await supabase.rpc("admin_resolve_user_identities", { p_user_ids: actorIds }) : { data: [] };
  const actorName = (id: string | null) => (actors ?? []).find((actor: { user_id: string; full_name: string | null }) => actor.user_id === id)?.full_name || "Equipa interna";
  const total = count ?? 0;
  const pageCount = Math.max(1, Math.ceil(total / pageSize));
  const href = (target: number) => `/dashboard/admin/contactos?${new URLSearchParams({ ...(status ? { estado: status } : {}), pagina: String(target) })}`;
  const canEmail = isEmailConfigured();
  const notice = params.result ? messages[params.result] : null;
  const success = ["success", "replied"].includes(params.result ?? "");

  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div className="dashboard-welcome">
      <span className="dashboard-kicker">Pedidos</span><h1>Mensagens de contacto</h1>
      <p>Mensagens enviadas pelo formulário público. Responda, registe notas e feche cada pedido.</p>
    </div></header>
    {notice ? <p role={success ? "status" : "alert"} className={success ? "account-success" : "form-error"}>{notice}</p> : null}
    <nav className="commerce-nav" aria-label="Filtrar mensagens">
      <Link href="/dashboard/admin/contactos" aria-current={!status && !selected ? "page" : undefined}>Em aberto e respondidas</Link>
      {Object.entries(statusLabels).map(([value, label]) => <Link key={value} href={"/dashboard/admin/contactos?estado=" + value} aria-current={status === value ? "page" : undefined}>{label}</Link>)}
    </nav>
    <section className={styles.panel} aria-label="Lista de mensagens">
      {error || eventsError ? <p role="alert">Não foi possível carregar todas as mensagens. Actualize a página antes de responder.</p> : null}
      {!error && !rows.length ? <p>Não existem mensagens neste filtro.</p> : null}
      <div className={styles.list}>{rows.map((row) => {
        const history = (events ?? []).filter((event) => event.message_id === row.id);
        return <article className={styles.item} key={row.id} data-highlight={selected === row.id}>
          <div className={styles.itemHead}><div><h3>{row.subject}</h3><small>{row.name} · {dateLabel(row.created_at)}</small></div><span className={styles.status} data-tone={row.status === "NEW" ? "warning" : row.status === "ANSWERED" ? "success" : undefined}>{statusLabels[row.status] ?? row.status}</span></div>
          <p className={styles.text}>{row.message}</p>
          <div className={styles.meta}><a href={`mailto:${row.email}?subject=${encodeURIComponent("Re: " + row.subject)}`}>{row.email}</a>{row.phone ? <a href={"tel:" + row.phone.replace(/[^+\d]/g, "")}>{row.phone}</a> : null}</div>
          {canEmail ? <form action={replyToContactMessage} className={styles.form}>
            <input type="hidden" name="message_id" value={row.id} /><input type="hidden" name="reply_key" value={crypto.randomUUID()} />
            <label className={styles.wide}>Responder por email<textarea name="body" required minLength={2} maxLength={5000} placeholder="A resposta é enviada para o email indicado pela pessoa." /></label>
            <div className={styles.actions}><button className="btn primary" type="submit">Enviar resposta</button></div>
          </form> : <p className={styles.hint}>O envio directo fica disponível quando a conta de email for configurada. Até lá, responda pela ligação de email acima e registe uma nota.</p>}
          <form action={updateContactMessage} className={styles.form}>
            <input type="hidden" name="message_id" value={row.id} />
            <label>Estado<select name="status" defaultValue={row.status}>{Object.entries(statusLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select></label>
            <label>Nota interna (opcional)<input name="note" maxLength={5000} placeholder="Ex.: respondido por telefone" /></label>
            <div className={styles.actions}><button className="btn" type="submit">Guardar</button></div>
          </form>
          {history.length ? <details className={styles.details} open={selected === row.id}><summary>Histórico ({history.length})</summary><ol className={styles.history}>{history.map((event) => <li key={event.id}><strong>{eventLabels[event.event_type] ?? event.event_type}</strong> <small>{actorName(event.actor_user_id)} · {dateLabel(event.created_at)}{event.old_status !== event.new_status ? ` · ${statusLabels[event.old_status ?? ""] ?? "—"} → ${statusLabels[event.new_status ?? ""] ?? "—"}` : ""}</small>{event.body ? <p>{event.body}</p> : null}</li>)}</ol></details> : null}
        </article>;
      })}</div>
      {pageCount > 1 ? <nav className={styles.pagination} aria-label="Paginação"><span>Página {page} de {pageCount}</span><div>{page > 1 ? <Link className="btn" href={href(page - 1)}>Anterior</Link> : null}{page < pageCount ? <Link className="btn" href={href(page + 1)}>Seguinte</Link> : null}</div></nav> : null}
    </section>
  </div></main>;
}
