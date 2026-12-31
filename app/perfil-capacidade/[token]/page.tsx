export const dynamic = "force-dynamic";
export const metadata = { robots: { index: false, follow: false } };

import { createHash } from "node:crypto";
import Link from "next/link";
import { notFound } from "next/navigation";
import styles from "@/components/operations.module.css";
import { dateLabel, publicTagLabels } from "@/lib/businesses/trust";
import { createClient } from "@/lib/supabase/server";

type Snapshot = Record<string, unknown>;
const asText = (value: unknown) => typeof value === "string" ? value : "";

export default async function SharedCapabilityProfile({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  if (!/^[0-9a-f]{64}$/.test(token)) notFound();

  const supabase = await createClient();
  const { data, error } = await supabase.rpc("read_business_capability_profile_share", {
    p_token_hash: createHash("sha256").update(token).digest("hex"),
  });
  if (error || !data || typeof data !== "object" || Array.isArray(data)) notFound();

  const snapshot = data as Snapshot;
  const businessName = asText(snapshot.business_name) || "Perfil de Capacidade Empresarial";
  const contacts = snapshot.contacts && typeof snapshot.contacts === "object" && !Array.isArray(snapshot.contacts)
    ? snapshot.contacts as Record<string, unknown> : {};
  const trustStatuses = Array.isArray(snapshot.trust_statuses)
    ? snapshot.trust_statuses.filter((value): value is string => typeof value === "string" && Object.hasOwn(publicTagLabels, value))
    : [];
  const recommendations = Array.isArray(snapshot.recommendations)
    ? snapshot.recommendations.filter((value): value is { issuer: string; text: string; version: number } =>
      Boolean(value && typeof value === "object" && typeof (value as { text?: unknown }).text === "string"))
    : [];
  const certifications = (Array.isArray(snapshot.certifications) ? snapshot.certifications : []) as { issuer: string; reference: string; scope: string; issued_on: string; expires_on: string | null }[];
  const offers = (Array.isArray(snapshot.offers) ? snapshot.offers : []).filter((value): value is string => typeof value === "string");
  const publicUrl = asText(snapshot.public_url);

  const contactList = [["Telefone", asText(contacts.phone)], ["Email", asText(contacts.email)], ["Website", asText(contacts.website)]].filter(([, value]) => value);

  return <main className="page"><div className="container" style={{ maxWidth: 960 }}>
    <header className="page-header"><span className="dashboard-kicker">Perfil de Capacidade Empresarial</span><h1 style={{ overflowWrap: "anywhere" }}>{businessName}</h1>
      <p>{asText(snapshot.description) || "Apresentação empresarial partilhada através do MozEmpresas."}</p>
      <div className="meta" aria-label="Classificações empresariais">{trustStatuses.map((tag) => <span className="tag" key={tag}>{publicTagLabels[tag]}</span>)}</div></header>
    <section className={styles.panel} aria-label="Resumo"><div className={styles.meta}><span>Actividade principal: <strong>{asText(snapshot.category) || "não indicada"}</strong></span>{asText(snapshot.location) ? <span>{asText(snapshot.location)}</span> : null}{contactList.map(([label, value]) => <span key={label}>{label}: {value}</span>)}{publicUrl.startsWith("/") ? <Link href={publicUrl}>Abrir perfil no directório</Link> : null}</div></section>
    {certifications.length ? <section className={styles.panel}><h2>Certificações</h2><div className={styles.list}>{certifications.map((item) => <article className={styles.item} key={item.issuer + item.reference}><div className={styles.itemHead}><div><h3>{item.scope}</h3><small>{item.issuer} · {item.reference} · emitido em {dateLabel(item.issued_on)}{item.expires_on ? ` · válido até ${dateLabel(item.expires_on)}` : ""}</small></div></div></article>)}</div></section> : null}
    {offers.length ? <section className={styles.panel}><h2>Produtos e serviços</h2><ul className={styles.history}>{offers.map((item) => <li key={item}>{item}</li>)}</ul></section> : null}
    {recommendations.length ? <section className={styles.panel}><h2>Referências empresariais</h2><div className={styles.list}>{recommendations.map((item, index) => <article className={styles.item} key={index}><h3 style={{ margin: 0, fontSize: 16 }}>{item.issuer || "Empresa recomendante"}</h3><p className={styles.text}>{item.text}</p></article>)}</div></section> : null}
    <p className={styles.hint} style={{ marginTop: 20 }}>Este perfil reúne informação partilhada pela empresa e recomendações cuja divulgação foi autorizada pelos respectivos emissores. Não constitui garantia de elegibilidade, desempenho ou adjudicação.</p>
  </div></main>;
}
