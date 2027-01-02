export const dynamic = "force-dynamic";

import { loadPriceSurcharge, withSurcharge } from "@/lib/finance/surcharge";
import Link from "next/link";
import { redirect } from "next/navigation";
import styles from "@/components/operations.module.css";
import { getManagedBusinessIds } from "@/lib/businesses/permissions";
import { createTrustRequest } from "@/lib/businesses/trust-actions";
import { closedTrustStatuses, dateLabel, isTagActive, priceLabel, trustErrorMessage, trustKinds, trustStatuses, type TrustKind } from "@/lib/businesses/trust";
import { createClient } from "@/lib/supabase/server";

type Tag = { tag_key: string; status: string; expires_at: string | null };
type Service = { id: string; price: number | string | null; active: boolean };

export default async function TrustPage({ searchParams }: { searchParams?: Promise<{ empresa?: string; erro?: string }> }) {
  const params = searchParams ? await searchParams : {};
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login?next=/dashboard/confianca");
  const managedIds = await getManagedBusinessIds(supabase, user.id);
  const { data: businesses } = managedIds.length ? await supabase.from("businesses").select("id,name").in("id", managedIds).is("archived_at", null).order("name") : { data: [] as { id: string; name: string }[] };
  const business = (businesses ?? []).find((item) => item.id === params.empresa) ?? businesses?.[0];

  if (!business) return <main className="dashboard-main"><div className="dashboard-content"><header className="dashboard-topbar"><div><h1>Verificação e dossiers</h1><p>Registe primeiro a sua empresa para pedir a verificação.</p></div><Link className="btn primary" href="/dashboard/empresas">Registar empresa</Link></header></div></main>;

  const [{ data: settings, error: settingsError }, { data: tags }, { data: requests, error: requestsError }] = await Promise.all([
    supabase.from("business_trust_settings").select("kind,service_id,checklist,validity_days"),
    supabase.from("business_special_tags").select("tag_key,status,expires_at").eq("business_id", business.id).in("tag_key", ["verified", "certified"]),
    supabase.from("business_trust_requests").select("id,kind,status,tender_title,tender_entity,tender_deadline,valid_until,created_at,updated_at").eq("business_id", business.id).order("created_at", { ascending: false }).limit(100),
  ]);
  const serviceIds = (settings ?? []).map((item) => item.service_id).filter((id): id is string => Boolean(id));
  const { data: services } = serviceIds.length ? await supabase.from("platform_services").select("id,price,active").in("id", serviceIds).eq("active", true) : { data: [] as Service[] };
  const surcharge = await loadPriceSurcharge(supabase);
  const tagOf = (key: string) => (tags as Tag[] | null)?.find((tag) => tag.tag_key === key);
  const hasStatus = ((tags ?? []) as Tag[]).some((tag) => isTagActive(tag));

  return <main className="dashboard-main"><div className="dashboard-content">
    <header className="dashboard-topbar"><div><span className="dashboard-kicker">Confiança empresarial</span><h1>Verificação e dossiers</h1><p>Peça a verificação ou a certificação de {business.name}, envie os documentos em privado e acompanhe cada decisão.</p></div><Link className="btn" href={"/dashboard/confianca/recomendacoes?empresa=" + business.id}>Cartas de recomendação</Link></header>
    {(businesses ?? []).length > 1 ? <nav className="commerce-nav" aria-label="Empresa">{businesses!.map((item) => <Link key={item.id} href={"?empresa=" + item.id} aria-current={item.id === business.id ? "page" : undefined}>{item.name}</Link>)}</nav> : null}
    {params.erro ? <p role="alert" className="form-error">{trustErrorMessage(params.erro)}</p> : null}
    {settingsError ? <p role="alert" className="notice">Não foi possível carregar os serviços de confiança. Tente novamente.</p> : null}

    {(Object.keys(trustKinds) as TrustKind[]).map((kind) => {
      const info = trustKinds[kind];
      const setting = settings?.find((item) => item.kind === kind);
      const service = (services as Service[] | null)?.find((item) => item.id === setting?.service_id && item.price !== null);
      const open = requests?.find((item) => item.kind === kind && !closedTrustStatuses.includes(item.status));
      const tag = kind === "DOSSIER" ? undefined : tagOf(kind.toLowerCase());
      const active = tag ? isTagActive(tag) : false;
      return <section className={styles.panel} key={kind} aria-labelledby={"trust-" + kind}>
        <div className={styles.itemHead}><div><h2 id={"trust-" + kind}>{info.request}</h2></div>{tag ? <span className={styles.status} data-tone={active ? "success" : "warning"}>{active ? `Activa${tag.expires_at ? " até " + dateLabel(new Date(new Date(tag.expires_at).getTime() - 1000).toISOString()) : ""}` : tag.status === "active" ? "Expirada" : tag.status === "suspended" ? "Suspensa" : "Revogada"}</span> : null}</div>
        <p>{info.description}</p>
        {service ? <p className={styles.meta}><span>Preço: <strong>{priceLabel(withSurcharge(service.price!, surcharge))}</strong></span>{setting?.validity_days ? <span>Validade: {setting.validity_days} dias</span> : null}</p> : null}
        {setting?.checklist.length ? <details className={styles.details}><summary>Documentos pedidos</summary><ul className={styles.history}>{setting.checklist.map((item: string) => <li key={item}>{item}</li>)}</ul></details> : null}
        {!service ? <p className={styles.hint}>Este serviço ainda não está disponível para pedidos.</p>
          : kind === "DOSSIER" ? !hasStatus ? <p className={styles.hint}>Para pedir um dossier, a empresa tem de estar verificada ou certificada.</p>
            : <details className={styles.details}><summary>Pedir dossier para um concurso</summary><form action={createTrustRequest} className={styles.form}>
              <input type="hidden" name="businessId" value={business.id} /><input type="hidden" name="kind" value={kind} />
              <label className={styles.wide}>Concurso<input name="title" required minLength={3} maxLength={200} /></label>
              <label>Entidade contratante<input name="entity" required minLength={2} maxLength={200} /></label>
              <label>Referência (opcional)<input name="reference" maxLength={120} /></label>
              <label>Prazo de entrega<input name="deadline" type="date" required min={new Date().toISOString().slice(0, 10)} /></label>
              <label className={styles.wide}>O que o dossier deve incluir<textarea name="scope" required minLength={10} maxLength={3000} /></label>
              <p className={`${styles.hint} ${styles.wide}`}>A preparação começa depois do pagamento e dos documentos. O dossier não garante a admissão nem a adjudicação.</p>
              <div className={styles.actions}><button className="btn primary" type="submit">Criar pedido</button></div>
            </form></details>
          : open ? <div><Link className="btn primary" href={"/dashboard/confianca/" + open.id}>Continuar o pedido · {trustStatuses[open.status]?.label}</Link></div>
          : <form action={createTrustRequest}><input type="hidden" name="businessId" value={business.id} /><input type="hidden" name="kind" value={kind} /><button className="btn primary" type="submit">{tag ? "Pedir renovação" : "Pedir " + info.request.toLowerCase()}</button></form>}
      </section>;
    })}

    <section className={styles.panel} aria-labelledby="trust-requests"><h2 id="trust-requests">Pedidos</h2>
      {requestsError ? <p role="alert">Não foi possível carregar os pedidos. A lista não deve ser entendida como vazia.</p> : requests?.length ? <div className={styles.list}>{requests.map((item) => <article className={styles.item} key={item.id}>
        <div className={styles.itemHead}><div><h3><Link href={"/dashboard/confianca/" + item.id}>{item.tender_title ?? trustKinds[item.kind as TrustKind].request}</Link></h3><small>{item.tender_entity ? `${item.tender_entity} · prazo ${dateLabel(item.tender_deadline)} · ` : ""}pedido em {dateLabel(item.created_at)}</small></div><span className={styles.status} data-tone={trustStatuses[item.status]?.tone}>{trustStatuses[item.status]?.label}</span></div>
      </article>)}</div> : <p>Ainda não existem pedidos.</p>}
    </section>
  </div></main>;
}
