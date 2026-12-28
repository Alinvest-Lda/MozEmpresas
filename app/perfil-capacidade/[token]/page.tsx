export const dynamic = "force-dynamic";
export const metadata = { robots: { index: false, follow: false } };

import { createHash } from "node:crypto";
import Link from "next/link";
import { notFound } from "next/navigation";
import { createClient } from "@/lib/supabase/server";

type Snapshot = Record<string, unknown>;
const asText = (value: unknown) => typeof value === "string" ? value : "";

export default async function SharedCapabilityProfile({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  if (!/^[0-9a-f]{64}$/i.test(token)) notFound();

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
    ? snapshot.trust_statuses.filter((value): value is string => typeof value === "string" && ["partner", "sponsor", "verified", "certified"].includes(value))
    : [];
  const recommendations = Array.isArray(snapshot.recommendations)
    ? snapshot.recommendations.filter((value): value is { text: string; version: number } =>
      Boolean(value && typeof value === "object" && typeof (value as { text?: unknown }).text === "string"))
    : [];
  const publicUrl = asText(snapshot.public_url);

  return (
    <main className="dashboard-main">
      <div className="dashboard-content" style={{maxWidth:960}}>
        <section className="business-presence-hero">
          <div className="business-presence-copy">
            <span className="dashboard-kicker">Perfil de Capacidade Empresarial</span>
            <h1>{businessName}</h1>
            <p>{asText(snapshot.description) || "Apresentação empresarial partilhada através do MozEmpresas."}</p>
            <div className="business-card-actions" style={{marginTop:18}}>
              {trustStatuses.map((tag) => <span className="tag" key={tag}>{tag}</span>)}
            </div>
          </div>
          <aside className="business-presence-status">
            <span>Actividade principal</span>
            <strong>{asText(snapshot.category) || "Não indicada"}</strong>
            <span>{asText(snapshot.location)}</span>
            {(publicUrl.startsWith("http") || publicUrl.startsWith("/")) && <Link className="text-link" href={publicUrl}>Abrir perfil no directório →</Link>}
          </aside>
        </section>

        <section className="business-manage-card" style={{marginBottom:18}}>
          <span className="dashboard-kicker">Contactos empresariais</span>
          <h2>Contactar a empresa</h2>
          <div className="business-manage-signals">
            {asText(contacts.phone) && <div className="business-manage-signal"><strong>Telefone</strong><span>{asText(contacts.phone)}</span></div>}
            {asText(contacts.email) && <div className="business-manage-signal"><strong>Email</strong><span>{asText(contacts.email)}</span></div>}
            {asText(contacts.website) && <div className="business-manage-signal"><strong>Website</strong><span>{asText(contacts.website)}</span></div>}
          </div>
        </section>

        {recommendations.length > 0 && (
          <section className="business-manage-card">
            <span className="dashboard-kicker">Recomendações autorizadas</span>
            <h2>Referências empresariais</h2>
            <div className="business-manage-signals">
              {recommendations.map((item, index) => (
                <blockquote className="business-manage-signal" key={index}>
                  <strong>{typeof (item as { issuer?: unknown }).issuer === "string" ? (item as { issuer: string }).issuer : "Empresa recomendante"}</strong>
                  <p>{item.text}</p>
                  <span>Versão aprovada: {item.version}</span>
                </blockquote>
              ))}
            </div>
          </section>
        )}
        <p className="muted" style={{marginTop:20,fontSize:12}}>
          Este perfil reúne informação partilhada pela empresa e recomendações cuja divulgação foi autorizada pelos respectivos emissores. Não constitui garantia de elegibilidade, desempenho ou adjudicação.
        </p>
      </div>
    </main>
  );
}
