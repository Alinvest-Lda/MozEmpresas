export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { withdrawApplication } from "@/lib/opportunities/actions";
import { applicationStatusLabels } from "@/lib/opportunities/types";
import styles from "@/components/operations.module.css";

type MyApplication = {
  application_id: string; status: string; cover_note: string | null; submitted_at: string; updated_at: string;
  business_name: string | null; opportunity_title: string; opportunity_slug: string; opportunity_status: string;
  organization: string | null; closes_at: string | null; last_note: string | null;
};
const messages: Record<string, string> = {
  withdrawn: "Candidatura retirada.",
  stale: "Esta candidatura já tem uma decisão final e não pode ser retirada.",
  error: "Não foi possível concluir a operação. Tente novamente.",
};
const tone = (status: string) => status === "ACCEPTED" ? "success" : status === "REJECTED" ? "danger" : undefined;
const dateLabel = (value: string) => new Date(value).toLocaleDateString("pt-MZ", { timeZone: "Africa/Maputo", dateStyle: "medium" });

export default async function MyApplicationsPage({ searchParams }: { searchParams?: Promise<{ result?: string }> }) {
  const query = searchParams ? await searchParams : {};
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login?next=/dashboard/candidaturas");
  const { data, error } = await supabase.rpc("list_my_opportunity_applications");
  const applications = (data ?? []) as MyApplication[];
  const notice = query.result ? messages[query.result] : null;

  return <main className="dashboard-main"><div className="dashboard-content">
    <header className="dashboard-topbar"><div className="dashboard-welcome">
      <span className="dashboard-kicker">Oportunidades</span>
      <h1>As minhas candidaturas</h1>
      <p>Acompanhe a resposta das entidades às oportunidades em que participou.</p>
    </div><Link className="btn" href="/oportunidades">Procurar oportunidades</Link></header>
    {notice ? <p role={query.result === "withdrawn" ? "status" : "alert"} className={query.result === "withdrawn" ? "account-success" : "form-error"}>{notice}</p> : null}
    <section className={styles.panel} aria-label="Candidaturas enviadas">
      {error ? <p role="alert">Não foi possível carregar as candidaturas. Actualize a página; a lista não deve ser entendida como vazia.</p>
      : applications.length ? <div className={styles.list}>{applications.map((item) => <article className={styles.item} key={item.application_id}>
        <div className={styles.itemHead}>
          <div><h3>{item.opportunity_title}</h3><small>{item.organization || "Entidade não indicada"} · enviada em {dateLabel(item.submitted_at)}{item.business_name ? ` em nome de ${item.business_name}` : ""}</small></div>
          <span className={styles.status} data-tone={tone(item.status)}>{applicationStatusLabels[item.status] ?? item.status}</span>
        </div>
        {item.last_note ? <p className={styles.text}><strong>Nota da entidade:</strong> {item.last_note}</p> : null}
        {item.cover_note ? <details className={styles.details}><summary>A nota que enviou</summary><p className={styles.text}>{item.cover_note}</p></details> : null}
        <div className={styles.actions}>
          {item.opportunity_status === "PUBLISHED" ? <Link className="text-link" href={"/oportunidades/" + item.opportunity_slug}>{item.status === "SUBMITTED" ? "Ver oportunidade ou actualizar a nota →" : "Ver oportunidade →"}</Link> : <span className={styles.hint}>A oportunidade já não está publicada.</span>}
          {["SUBMITTED", "UNDER_REVIEW", "SHORTLISTED"].includes(item.status) ? <form action={withdrawApplication}><input type="hidden" name="application_id" value={item.application_id} /><button className="btn" type="submit">Retirar candidatura</button></form> : null}
        </div>
      </article>)}</div> : <p>Ainda não participou em nenhuma oportunidade.</p>}
    </section>
  </div></main>;
}
