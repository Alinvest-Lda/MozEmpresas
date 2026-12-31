export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
import { moderateReview } from "@/lib/reviews/actions";
import styles from "@/components/operations.module.css";

const messages: Record<string, string> = {
  success: "Visibilidade da avaliação actualizada.",
  invalid: "Indique uma justificação com pelo menos 8 caracteres.",
  error: "Não foi possível actualizar a avaliação. Actualize a página e tente novamente.",
};
const pageSize = 30;

export default async function ReviewsAdminPage({ searchParams }: { searchParams?: Promise<{ result?: string; pagina?: string }> }) {
  const params = searchParams ? await searchParams : {};
  const { supabase, authorized } = await getPlatformPermissionContext("content.manage");
  if (!authorized) redirect("/dashboard/admin");
  const page = Math.max(1, Math.min(10000, Number.parseInt(params.pagina ?? "1", 10) || 1));
  const { data, count, error } = await supabase.from("reviews").select("id,resource_id,rating,body,created_at,hidden_at", { count: "exact" }).eq("resource_type", "BUSINESS").order("created_at", { ascending: false }).range((page - 1) * pageSize, page * pageSize - 1);
  const reviews = data ?? [];
  const { data: businesses } = reviews.length ? await supabase.from("businesses").select("id,name,slug").in("id", [...new Set(reviews.map((review) => review.resource_id))]) : { data: [] };
  const pageCount = Math.max(1, Math.ceil((count ?? 0) / pageSize));
  const notice = params.result ? messages[params.result] : null;
  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div className="dashboard-welcome"><span className="dashboard-kicker">Moderação</span><h1>Avaliações de empresas</h1><p>Só compradores com um pedido concluído pelo vendedor podem avaliar. Oculte apenas conteúdo ofensivo, falso ou com dados pessoais.</p></div></header>
    {notice ? <p role={params.result === "success" ? "status" : "alert"} className={params.result === "success" ? "account-success" : "form-error"}>{notice}</p> : null}
    <section className={styles.panel} aria-label="Avaliações">
      {error ? <p role="alert">Não foi possível carregar as avaliações.</p> : reviews.length ? <div className={styles.list}>{reviews.map((review) => {
        const business = (businesses ?? []).find((row) => row.id === review.resource_id);
        return <article className={styles.item} key={review.id}>
          <div className={styles.itemHead}><div><h3>{business ? <Link href={"/empresas/" + business.slug}>{business.name}</Link> : "Empresa não pública"}</h3><small>{review.rating} em 5 · {new Date(review.created_at).toLocaleDateString("pt-MZ")}</small></div><span className={styles.status} data-tone={review.hidden_at ? "danger" : "success"}>{review.hidden_at ? "Oculta" : "Visível"}</span></div>
          <p className={styles.text}>{review.body || "Sem comentário."}</p>
          <form action={moderateReview} className={styles.form}><input type="hidden" name="review_id" value={review.id} /><input type="hidden" name="hidden" value={review.hidden_at ? "false" : "true"} /><label className={styles.wide}>Justificação<input name="reason" required minLength={8} maxLength={500} /></label><div className={styles.actions}><button className="btn" type="submit">{review.hidden_at ? "Voltar a mostrar" : "Ocultar avaliação"}</button></div></form>
        </article>;
      })}</div> : <p>Ainda não existem avaliações.</p>}
      {pageCount > 1 ? <nav className={styles.pagination} aria-label="Paginação"><span>Página {page} de {pageCount}</span><div>{page > 1 ? <Link className="btn" href={"?pagina=" + (page - 1)}>Anterior</Link> : null}{page < pageCount ? <Link className="btn" href={"?pagina=" + (page + 1)}>Seguinte</Link> : null}</div></nav> : null}
    </section>
  </div></main>;
}
