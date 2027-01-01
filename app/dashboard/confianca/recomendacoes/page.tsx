export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { AttachmentInput } from "@/components/attachment-input";
import { RecommendationForm, RecommenderPicker } from "@/components/recommendation-form";
import styles from "@/components/operations.module.css";
import { getManagedBusinessIds } from "@/lib/businesses/permissions";
import { createCapabilityShare, requestRecommendation, respondToRecommendation, revokeCapabilityShare, revokeRecommendation } from "@/lib/businesses/recommendation-actions";
import { dateLabel, isTagActive } from "@/lib/businesses/trust";
import { createClient } from "@/lib/supabase/server";

type Row = {
  id: string; incoming: boolean; counterpart_name: string | null; invited_email: string | null; invitation_expires_at: string | null;
  relationship_description: string; proposed_text: string | null; has_document: boolean; share_in_capability_profile: boolean; status: string; approved_at: string | null; created_at: string;
};
const labels: Record<string, { label: string; tone?: string }> = { pending: { label: "A aguardar resposta", tone: "warning" }, approved: { label: "Aprovada", tone: "success" }, declined: { label: "Recusada", tone: "danger" }, revoked: { label: "Revogada", tone: "danger" } };

export default async function RecommendationsPage({ searchParams }: { searchParams?: Promise<{ empresa?: string }> }) {
  const params = searchParams ? await searchParams : {};
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login?next=/dashboard/confianca/recomendacoes");
  const managedIds = await getManagedBusinessIds(supabase, user.id);
  const { data: businesses } = managedIds.length ? await supabase.from("businesses").select("id,name,is_public").in("id", managedIds).is("archived_at", null).order("name") : { data: [] as { id: string; name: string; is_public: boolean }[] };
  const business = (businesses ?? []).find((item) => item.id === params.empresa) ?? businesses?.[0];
  if (!business) return <main className="dashboard-main"><div className="dashboard-content"><header className="dashboard-topbar"><div><h1>Cartas de recomendação</h1><p>Registe primeiro a sua empresa.</p></div><Link className="btn primary" href="/dashboard/empresas">Registar empresa</Link></header></div></main>;

  const [{ data, error }, { data: tag }, { data: shares }] = await Promise.all([
    supabase.rpc("list_business_recommendations", { p_business_id: business.id }),
    supabase.from("business_special_tags").select("status,expires_at").eq("business_id", business.id).eq("tag_key", "certified").maybeSingle(),
    supabase.from("business_capability_profile_shares").select("id,created_at,expires_at,revoked_at").eq("business_id", business.id).order("created_at", { ascending: false }).limit(30),
  ]);
  const rows = (data ?? []) as Row[];
  const incoming = rows.filter((row) => row.incoming);
  const outgoing = rows.filter((row) => !row.incoming);
  const certified = Boolean(tag && isTagActive(tag));
  const shareable = outgoing.filter((row) => row.status === "approved" && row.share_in_capability_profile);

  return <main className="dashboard-main"><div className="dashboard-content">
    <header className="dashboard-topbar"><div><span className="dashboard-kicker">{business.name}</span><h1>Cartas de recomendação</h1><p>Peça cartas a empresas que foram suas clientes e responda aos pedidos que recebe. Quem emite decide o texto final e pode revogá-lo.</p></div><Link className="btn" href={"/dashboard/confianca?empresa=" + business.id}>Verificação e dossiers</Link></header>
    {(businesses ?? []).length > 1 ? <nav className="commerce-nav" aria-label="Empresa">{businesses!.map((item) => <Link key={item.id} href={"?empresa=" + item.id} aria-current={item.id === business.id ? "page" : undefined}>{item.name}</Link>)}</nav> : null}
    {error ? <p role="alert" className="notice">Não foi possível carregar as cartas. As listas não devem ser entendidas como vazias.</p> : null}

    <section className={styles.panel} aria-labelledby="incoming"><h2 id="incoming">Pedidos recebidos</h2>
      {incoming.length ? <div className={styles.list}>{incoming.map((row) => <article className={styles.item} key={row.id}>
        <div className={styles.itemHead}><div><h3>{row.counterpart_name}</h3><small>Pedido em {dateLabel(row.created_at)}</small></div><span className={styles.status} data-tone={labels[row.status]?.tone}>{labels[row.status]?.label}</span></div>
        <p className={styles.text}>{row.relationship_description}</p>
        {row.status === "pending" ? <>
          <RecommendationForm action={respondToRecommendation} submitLabel="Aprovar esta carta" primary><input type="hidden" name="recommendationId" value={row.id} /><input type="hidden" name="decision" value="approve_text" />
            <label className={styles.wide}>Texto final da carta<textarea name="approvedText" required minLength={30} maxLength={12000} rows={7} defaultValue={row.proposed_text ?? ""} /></label>
            <label className={styles.wide} style={{ display: "flex", alignItems: "center", gap: 10 }}><input type="checkbox" name="share" style={{ width: 18, minHeight: 18 }} />Autorizo {row.counterpart_name} a mostrar este texto no Perfil de Capacidade</label></RecommendationForm>
          <details className={styles.details}><summary>Enviar uma carta própria em PDF</summary><RecommendationForm action={respondToRecommendation} submitLabel="Aprovar e enviar PDF"><input type="hidden" name="recommendationId" value={row.id} /><input type="hidden" name="decision" value="upload_document" /><label className={styles.wide}>Carta assinada (PDF até 4 MB)<AttachmentInput name="document" accept="application/pdf" required /></label></RecommendationForm></details>
          <details className={styles.details}><summary>Recusar o pedido</summary><RecommendationForm action={respondToRecommendation} submitLabel="Confirmar recusa"><input type="hidden" name="recommendationId" value={row.id} /><input type="hidden" name="decision" value="decline" /></RecommendationForm></details>
        </> : row.status === "approved" ? <><div><Link className="btn" href={"/dashboard/recomendacoes/" + row.id} prefetch={false}>Ver carta</Link></div>
          <details className={styles.details}><summary>Revogar carta</summary><RecommendationForm action={revokeRecommendation} submitLabel="Revogar"><input type="hidden" name="recommendationId" value={row.id} /><label className={styles.wide}>Motivo<input name="reason" required minLength={8} maxLength={500} /></label></RecommendationForm></details></> : null}
      </article>)}</div> : <p>Ainda não recebeu pedidos.</p>}
    </section>

    <section className={styles.panel} aria-labelledby="outgoing"><h2 id="outgoing">Cartas pedidas pela empresa</h2>
      {certified ? <details className={styles.details}><summary>Pedir carta de recomendação</summary><RecommendationForm action={requestRecommendation} submitLabel="Enviar pedido" primary><input type="hidden" name="businessId" value={business.id} />
        <RecommenderPicker businessId={business.id} />
        <label className={styles.wide}>Relação comercial<textarea name="relationshipDescription" required minLength={8} maxLength={1000} placeholder="O que forneceu, quando e onde." /></label>
        <label className={styles.wide}>Texto sugerido (opcional)<textarea name="proposedText" maxLength={12000} placeholder="A outra empresa pode alterá-lo ou recusá-lo." /></label></RecommendationForm></details>
        : <p>Os pedidos de cartas estão disponíveis para empresas certificadas. <Link className="text-link" href={"/dashboard/confianca?empresa=" + business.id}>Ver a certificação</Link></p>}
      {outgoing.length ? <div className={styles.list}>{outgoing.map((row) => <article className={styles.item} key={row.id}>
        <div className={styles.itemHead}><div><h3>{row.counterpart_name ?? row.invited_email ?? "Empresa"}</h3><small>Pedido em {dateLabel(row.created_at)}{row.approved_at ? ` · aprovada em ${dateLabel(row.approved_at)}` : ""}{row.status === "pending" && row.invitation_expires_at ? ` · convite válido até ${dateLabel(row.invitation_expires_at)}` : ""}</small></div><span className={styles.status} data-tone={labels[row.status]?.tone}>{labels[row.status]?.label}</span></div>
        {row.status === "approved" ? <><div className={styles.meta}><span>{row.has_document ? "Documento PDF" : "Carta com a identidade da empresa emissora"}</span><span>{row.share_in_capability_profile ? "Pode constar do Perfil de Capacidade" : "Uso privado"}</span></div><div><Link className="btn" href={"/dashboard/recomendacoes/" + row.id} prefetch={false}>Abrir carta</Link></div></> : null}
        {row.status === "pending" && row.invited_email ? <p className={styles.hint}>Para renovar o convite, repita o pedido com o mesmo email. A ligação anterior deixa de funcionar.</p> : null}
      </article>)}</div> : null}
    </section>

    <section className={styles.panel} aria-labelledby="capability"><h2 id="capability">Perfil de Capacidade</h2><p>Uma página para enviar a clientes e entidades contratantes. Mostra sempre os dados actuais e deixa de abrir se a certificação terminar.</p>
      {!certified ? <p>Disponível para empresas certificadas.</p> : !business.is_public ? <p>Torne primeiro o perfil da empresa público. <Link className="text-link" href={"/dashboard/empresas/" + business.id}>Editar empresa</Link></p>
        : <RecommendationForm action={createCapabilityShare} submitLabel="Criar ligação" primary><input type="hidden" name="businessId" value={business.id} />
          <fieldset className={styles.wide} style={{ display: "grid", gap: 10, border: 0, margin: 0, padding: 0 }}><legend style={{ fontSize: 13, fontWeight: 700, marginBottom: 8 }}>O que mostrar</legend>
            {[["contacts", "Contactos da empresa", ""], ["certifications", "Certificados conferidos", ""], ...shareable.map((row) => ["recommendations", `Carta de ${row.counterpart_name}`, row.id])].map(([name, label, value]) => <label key={name + value} style={{ display: "flex", alignItems: "center", gap: 10 }}><input type="checkbox" name={name} value={value || "on"} defaultChecked style={{ width: 18, minHeight: 18 }} />{label}</label>)}</fieldset>
          <label>Válida até (vazio: sem prazo)<input type="date" name="expiresOn" min={new Date().toISOString().slice(0, 10)} /></label></RecommendationForm>}
      {shares?.length ? <div className={styles.list}>{shares.map((share) => { const ended = Boolean(share.revoked_at) || Boolean(share.expires_at && new Date(share.expires_at) <= new Date()); return <article className={styles.item} key={share.id}><div className={styles.itemHead}><div><h3>Ligação de {dateLabel(share.created_at, true)}</h3><small>{share.expires_at ? `Válida até ${dateLabel(share.expires_at)}` : "Sem prazo"}</small></div><span className={styles.status} data-tone={ended ? "danger" : "success"}>{share.revoked_at ? "Revogada" : ended ? "Expirada" : "Activa"}</span></div>
        {ended ? null : <RecommendationForm action={revokeCapabilityShare} submitLabel="Revogar ligação"><input type="hidden" name="shareId" value={share.id} /></RecommendationForm>}</article>; })}</div> : null}
    </section>
  </div></main>;
}
