export const dynamic = "force-dynamic";

import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { decideApplication } from "@/lib/opportunities/actions";
import { partnerApplicationTransitions } from "@/lib/opportunities/state-machine";
import { applicationStatusLabels } from "@/lib/opportunities/types";
import { isValidOpportunityId } from "@/lib/opportunities/validation";
import styles from "@/components/operations.module.css";

type Application = {
  application_id: string; status: string; cover_note: string | null; submitted_at: string; updated_at: string;
  applicant_name: string; applicant_email: string | null; business_name: string | null; business_slug: string | null;
  business_phone: string | null; business_email: string | null;
};
type ApplicationEvent = { id: string; application_id: string; old_status: string | null; new_status: string; note: string | null; created_at: string };

const messages: Record<string, string> = {
  success: "Decisão registada. O candidato foi notificado.",
  note: "Para não seleccionar uma candidatura, explique o motivo ao candidato (mínimo 8 caracteres).",
  stale: "O estado da candidatura mudou entretanto. Reveja a lista antes de decidir.",
  error: "Não foi possível registar a decisão. Verifique os dados e tente novamente.",
};
const tone = (status: string) => status === "ACCEPTED" ? "success" : status === "REJECTED" ? "danger" : status === "SUBMITTED" ? "warning" : undefined;
const dateLabel = (value: string) => new Date(value).toLocaleString("pt-MZ", { timeZone: "Africa/Maputo", dateStyle: "medium", timeStyle: "short" });

export default async function ReceivedApplicationsPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams?: Promise<{ result?: string }> }) {
  const { id } = await params;
  const query = searchParams ? await searchParams : {};
  if (!isValidOpportunityId(id)) notFound();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login?next=/dashboard/oportunidades/" + id + "/candidaturas");
  const { data: opportunity } = await supabase.from("opportunities").select("id,title,status,closes_at").eq("id", id).eq("owner_id", user.id).maybeSingle();
  if (!opportunity) notFound();

  const { data, error } = await supabase.rpc("list_received_opportunity_applications", { p_opportunity_id: id });
  const applications = (data ?? []) as Application[];
  const { data: eventRows } = applications.length
    ? await supabase.from("opportunity_application_events").select("id,application_id,old_status,new_status,note,created_at").in("application_id", applications.map((item) => item.application_id)).order("created_at", { ascending: false })
    : { data: [] };
  const events = (eventRows ?? []) as ApplicationEvent[];
  const notice = query.result ? messages[query.result] : null;

  return <main className="dashboard-main"><div className="dashboard-content">
    <Link href="/dashboard/oportunidades" className="text-link">← Voltar às oportunidades</Link>
    <header className="dashboard-topbar"><div className="dashboard-welcome">
      <span className="dashboard-kicker">Oportunidades · Candidaturas recebidas</span>
      <h1>{opportunity.title}</h1>
      <p>Analise cada candidatura e comunique a decisão. O candidato recebe uma notificação com a nota que escrever.</p>
    </div></header>
    {notice ? <p role={query.result === "success" ? "status" : "alert"} className={query.result === "success" ? "account-success" : "form-error"}>{notice}</p> : null}
    <section className={styles.panel} aria-labelledby="applications-title">
      <h2 id="applications-title">{error ? "Candidaturas" : `${applications.length} candidatura${applications.length === 1 ? "" : "s"}`}</h2>
      {error ? <p role="alert">Não foi possível carregar as candidaturas. Actualize a página; a lista não deve ser entendida como vazia.</p>
      : applications.length ? <div className={styles.list}>{applications.map((item) => {
        const next = partnerApplicationTransitions[item.status] ?? [];
        const history = events.filter((event) => event.application_id === item.application_id);
        return <article className={styles.item} key={item.application_id}>
          <div className={styles.itemHead}>
            <div><h3>{item.applicant_name}{item.business_name ? ` · ${item.business_name}` : ""}</h3><small>Recebida em {dateLabel(item.submitted_at)}</small></div>
            <span className={styles.status} data-tone={tone(item.status)}>{applicationStatusLabels[item.status] ?? item.status}</span>
          </div>
          <p className={styles.text}>{item.cover_note || "O candidato não acrescentou uma nota."}</p>
          <div className={styles.meta}>
            {item.applicant_email ? <a href={"mailto:" + item.applicant_email}>{item.applicant_email}</a> : null}
            {item.business_email && item.business_email !== item.applicant_email ? <a href={"mailto:" + item.business_email}>{item.business_email}</a> : null}
            {item.business_phone ? <a href={"tel:" + item.business_phone.replace(/[^+\d]/g, "")}>{item.business_phone}</a> : null}
            {item.business_slug ? <Link href={"/empresas/" + item.business_slug}>Ver perfil da empresa</Link> : null}
          </div>
          {next.length ? <form action={decideApplication} className={styles.form}>
            <input type="hidden" name="opportunity_id" value={opportunity.id} />
            <input type="hidden" name="application_id" value={item.application_id} />
            <label>Decisão<select name="status" required defaultValue=""><option value="" disabled>Escolher decisão</option>{next.map((status) => <option key={status} value={status}>{applicationStatusLabels[status]}</option>)}</select></label>
            <label className={styles.wide}>Nota para o candidato<textarea name="note" maxLength={1000} placeholder="Próximos passos ou motivo. Obrigatória quando a candidatura não é seleccionada." /></label>
            <div className={styles.actions}><button className="btn primary" type="submit">Comunicar decisão</button></div>
          </form> : null}
          {history.length ? <details className={styles.details}><summary>Histórico ({history.length})</summary><ol className={styles.history}>{history.map((event) => <li key={event.id}><strong>{applicationStatusLabels[event.new_status] ?? event.new_status}</strong> <small>{dateLabel(event.created_at)}</small>{event.note ? <p>{event.note}</p> : null}</li>)}</ol></details> : null}
        </article>;
      })}</div> : <p>Ainda não recebeu candidaturas para esta oportunidade.</p>}
    </section>
  </div></main>;
}
