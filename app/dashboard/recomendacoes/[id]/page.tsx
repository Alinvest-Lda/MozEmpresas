export const dynamic = "force-dynamic";
export const metadata = { robots: { index: false, follow: false } };

import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { isUuid } from "@/lib/businesses/trust";
import { PrintRecommendationLetter } from "@/components/print-recommendation-letter";

type Letter = {
  beneficiary: string; text: string | null; document_path: string | null; version: number; approved_at: string; fingerprint: string;
  issuer: { name: string; logo_url: string | null; location: string | null; phone: string | null; email: string | null; website: string | null };
};

export default async function BusinessRecommendationLetter({ params }: { params: Promise<{ id:string }> }) {
  const { id } = await params;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  if (!isUuid(id)) notFound();

  // The database checks the parties and records the reading. Either company may have a private profile.
  const { data } = await supabase.rpc("read_business_recommendation_letter", { p_recommendation_id: id });
  if (!data) notFound();
  const letter = data as Letter;
  const { issuer } = letter;

  let documentUrl: string | null = null;
  if (letter.document_path) {
    const { data: signed } = await supabase.storage.from("business-recommendations")
      .createSignedUrl(letter.document_path, 300);
    documentUrl = signed?.signedUrl ?? null;
  }

  return (
    <main className="dashboard-main">
      <style>{`
        .recommendation-letter-shell{max-width:900px;margin:24px auto;background:var(--color-surface);border:1px solid var(--color-border);padding:var(--panel-space);color:var(--color-text)}
        .recommendation-letter-head{display:flex;justify-content:space-between;align-items:flex-start;gap:24px;border-bottom:3px solid #173d50;padding-bottom:24px}
        .recommendation-letter-logo{max-width:180px;max-height:90px;object-fit:contain}
        .recommendation-letter-company{font-size:var(--text-figure);font-weight:750;letter-spacing:-.02em}
        .recommendation-letter-contacts{font-size:12px;color:var(--color-text-muted);line-height:1.7;text-align:right}
        .recommendation-letter-body{min-height:360px;padding:42px 0;font-size:var(--text-card);line-height:1.9;white-space:pre-wrap}
        .recommendation-letter-footer{border-top:1px solid var(--color-border);padding-top:20px;color:var(--color-text-muted);font-size:12px}
@media print{@page{margin:0}body{background:var(--color-surface)!important}body *{visibility:hidden}.recommendation-letter-shell,.recommendation-letter-shell *{visibility:visible}.recommendation-letter-shell{position:absolute;inset:0 0 auto;max-width:none;margin:0;border:0;padding:18mm 16mm}}
      `}</style>
      <div className="dashboard-content" style={{maxWidth:1000}}>
        <div className="recommendation-letter-controls" style={{display:"flex",justifyContent:"space-between",gap:12,alignItems:"center",margin:"18px 0"}}>
          <Link className="text-link" href="/dashboard/confianca/recomendacoes">Voltar às cartas</Link>
          {letter.text && <PrintRecommendationLetter />}
        </div>
        {letter.text ? (
          <article className="recommendation-letter-shell">
            <header className="recommendation-letter-head">
              <div>
                {issuer.logo_url && <img className="recommendation-letter-logo" src={issuer.logo_url} alt={issuer.name}/>}
                <div className="recommendation-letter-company">{issuer.name}</div>
              </div>
              <div className="recommendation-letter-contacts">
                {issuer.location && <div>{issuer.location}</div>}
                {issuer.phone && <div>{issuer.phone}</div>}
                {issuer.email && <div>{issuer.email}</div>}
                {issuer.website && <div>{issuer.website}</div>}
              </div>
            </header>
            <div style={{display:"flex",justifyContent:"space-between",gap:16,marginTop:32,fontSize:13}}>
              <strong>CARTA ABONATÓRIA / RECOMENDAÇÃO EMPRESARIAL</strong>
              <span>{new Intl.DateTimeFormat("pt-MZ",{day:"2-digit",month:"long",year:"numeric",timeZone:"Africa/Maputo"}).format(new Date(letter.approved_at))}</span>
            </div>
            <p style={{marginTop:28,fontSize:14}}>À atenção de quem possa interessar,<br />Referente a: <strong>{letter.beneficiary}</strong></p>
            <div className="recommendation-letter-body">{letter.text}</div>
            <footer className="recommendation-letter-footer">
              <strong>{issuer.name}</strong>
              <div>Versão aprovada: {letter.version}</div>
              <div style={{overflowWrap:"anywhere"}}>Impressão digital do texto (SHA-256): {letter.fingerprint}</div>
              <div>Documento apresentado através do MozEmpresas. A aprovação e a responsabilidade pelo conteúdo pertencem à empresa emissora.</div>
            </footer>
          </article>
        ) : documentUrl ? (
          <section className="business-manage-card">
            <span className="dashboard-kicker">Documento aprovado pela empresa emissora</span>
            <h1>{issuer.name}</h1>
            <p>Carta emitida a favor de {letter.beneficiary}. O ficheiro permanece privado e a ligação dura cinco minutos.</p>
            <p className="muted" style={{overflowWrap:"anywhere",fontSize:12}}>Impressão digital do ficheiro (SHA-256): {letter.fingerprint}</p>
            <a className="btn primary" href={documentUrl} target="_blank" rel="noreferrer">Abrir documento PDF</a>
          </section>
        ) : (
          <p className="notice">O documento aprovado não está disponível neste momento.</p>
        )}
      </div>
    </main>
  );
}
