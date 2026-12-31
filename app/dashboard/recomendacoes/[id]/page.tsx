export const dynamic = "force-dynamic";
export const metadata = { robots: { index: false, follow: false } };

import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { canManageBusiness } from "@/lib/businesses/permissions";
import { PrintRecommendationLetter } from "@/components/print-recommendation-letter";

export default async function BusinessRecommendationLetter({ params }: { params: Promise<{ id:string }> }) {
  const { id } = await params;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const { data: recommendation } = await supabase.from("business_recommendations")
    .select("id,beneficiary_business_id,recommender_business_id,status,approved_text,approved_document_path,approved_version,approved_at")
    .eq("id", id).maybeSingle();
  if (!recommendation || recommendation.status !== "approved" || !recommendation.recommender_business_id) notFound();

  const [canManageBeneficiary, canManageRecommender] = await Promise.all([
    canManageBusiness(supabase, user.id, recommendation.beneficiary_business_id),
    canManageBusiness(supabase, user.id, recommendation.recommender_business_id),
  ]);
  if (!canManageBeneficiary && !canManageRecommender) notFound();

  const [{ data: issuer }, { data: beneficiary }] = await Promise.all([
    supabase.from("businesses").select("name,logo_url,location,phone,email,website").eq("id", recommendation.recommender_business_id).maybeSingle(),
    supabase.from("businesses").select("name").eq("id", recommendation.beneficiary_business_id).maybeSingle(),
  ]);
  if (!issuer || !beneficiary) notFound();

  let documentUrl: string | null = null;
  if (recommendation.approved_document_path) {
    const { data } = await supabase.storage.from("business-recommendations")
      .createSignedUrl(recommendation.approved_document_path, 300);
    documentUrl = data?.signedUrl ?? null;
  }

  return (
    <main className="dashboard-main">
      <style>{`
        .recommendation-letter-shell{max-width:900px;margin:24px auto;background:#fff;border:1px solid #e5e7eb;padding:clamp(24px,5vw,64px);color:#17212b}
        .recommendation-letter-head{display:flex;justify-content:space-between;align-items:flex-start;gap:24px;border-bottom:3px solid #173d50;padding-bottom:24px}
        .recommendation-letter-logo{max-width:180px;max-height:90px;object-fit:contain}
        .recommendation-letter-company{font-size:24px;font-weight:750;letter-spacing:-.03em}
        .recommendation-letter-contacts{font-size:12px;color:#64748b;line-height:1.7;text-align:right}
        .recommendation-letter-body{min-height:360px;padding:42px 0;font-size:16px;line-height:1.9;white-space:pre-wrap}
        .recommendation-letter-footer{border-top:1px solid #dbe2e8;padding-top:20px;color:#64748b;font-size:12px}
        @media print{body{background:#fff!important}.dashboard-main{padding:0!important}.recommendation-letter-shell{max-width:none;margin:0;border:0;padding:18mm 16mm;min-height:260mm}.recommendation-letter-controls{display:none!important}}
      `}</style>
      <div className="dashboard-content" style={{maxWidth:1000}}>
        <div className="recommendation-letter-controls" style={{display:"flex",justifyContent:"space-between",gap:12,alignItems:"center",margin:"18px 0"}}>
          <Link className="text-link" href={"/dashboard/empresas/" + recommendation.beneficiary_business_id}>Voltar à gestão da empresa</Link>
          {recommendation.approved_text && <PrintRecommendationLetter />}
        </div>
        {recommendation.approved_text ? (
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
              <span>{new Intl.DateTimeFormat("pt-MZ",{day:"2-digit",month:"long",year:"numeric"}).format(new Date(recommendation.approved_at ?? Date.now()))}</span>
            </div>
            <p style={{marginTop:28,fontSize:14}}>À atenção de quem possa interessar,</p>
            <div className="recommendation-letter-body">{recommendation.approved_text}</div>
            <footer className="recommendation-letter-footer">
              <strong>{issuer.name}</strong>
              <div>Versão aprovada: {recommendation.approved_version}</div>
              <div>Documento apresentado através do MozEmpresas. A aprovação e a responsabilidade pelo conteúdo pertencem à empresa emissora.</div>
            </footer>
          </article>
        ) : documentUrl ? (
          <section className="business-manage-card">
            <span className="dashboard-kicker">Documento aprovado pela empresa emissora</span>
            <h1>{issuer.name}</h1>
            <p>O documento original foi carregado pela empresa recomendante e permanece privado.</p>
            <a className="btn primary" href={documentUrl} target="_blank" rel="noreferrer">Abrir documento PDF</a>
          </section>
        ) : (
          <p className="notice">O documento aprovado não está disponível neste momento.</p>
        )}
      </div>
    </main>
  );
}
