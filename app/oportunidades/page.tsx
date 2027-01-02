export const dynamic="force-dynamic";
import { NavIcon } from "@/components/nav-icon";
import Link from"next/link";
import{Fragment}from"react";
import{createClient}from"@/lib/supabase/server";
import{allOpportunityTypeLabels as labels,opportunityTypeIcon,opportunityTypes}from"@/lib/opportunities/types";
import{PublicAd}from"@/components/public-ad";
import{SaveSearchButton}from"@/components/save-to-mozempresas";

function dateLabel(value:string|null){return value?new Date(value).toLocaleDateString("pt-MZ",{day:"2-digit",month:"short",year:"numeric"}):"Prazo não indicado"}

export default async function OpportunitiesPage({searchParams}:{searchParams?:Promise<{q?:string;type?:string;application?:string}>}){
 const params=searchParams?await searchParams:{};
 const supabase=await createClient();
 const q=(params.q||"").trim(),type=params.type||"",application=params.application||"";
 let query=supabase.from("opportunities").select("id,title,slug,type,description,organization,location,opens_at,closes_at").eq("status","PUBLISHED");
 if(type)query=query.eq("type",type);
 if(q){const term=q.replace(/[,%()]/g," ").trim();if(term)query=query.or(`title.ilike.%${term}%,description.ilike.%${term}%,organization.ilike.%${term}%,location.ilike.%${term}%`);}
 const nowIso=new Date().toISOString();
 query=query.or(`opens_at.is.null,opens_at.lte.${nowIso}`).or(`closes_at.is.null,closes_at.gte.${nowIso}`);
 const{data:items}=await query.order("closes_at",{ascending:true,nullsFirst:false}).limit(60);
 const opportunities=items??[];
 return <main className="page opportunities-hub"><div className="container">
  <section className="opportunities-hero"><div><span className="eyebrow">Oportunidades</span><h1>Possibilidades abertas por organizações.</h1><p>Financiamento, desenvolvimento empresarial, apoio a empreendedores, iniciativas juvenis, formação e capacitação, e internacionalização. Aqui, uma oportunidade significa que existe uma possibilidade concreta de acesso, candidatura ou participação.</p></div><div className="opportunities-definition"><span>COMO FUNCIONA</span><strong>Aceder · candidatar-se · participar</strong><small>Produtos, serviços e publicidade têm os seus próprios espaços.</small></div></section>
  {application&&<div className="opportunity-feedback" role={application==="submitted"?"status":"alert"}>{application==="submitted"?"A sua participação foi registada.":application==="closed"?"Esta oportunidade não está a aceitar participações neste momento.":application==="forbidden"?"Não tem permissão para responder em nome da empresa seleccionada.": "Não foi possível registar a participação. Tente novamente."}</div>}
  <PublicAd surface="OPPORTUNITIES" slot="BILLBOARD" context={{query:q,type}} interests={[q,type].filter(Boolean)} />
  <PublicAd surface="OPPORTUNITIES" slot="FEATURED" context={{query:q,type,placement:"featured"}} interests={[q,type,"featured"].filter(Boolean)} />
  <form className="opportunities-filter" method="get"><div className="opportunity-search"><span><NavIcon name="search" /></span><input name="q" aria-label="Pesquisar" defaultValue={q} placeholder="Pesquisar por título, organização ou localização"/></div><select name="type" aria-label="Tipo" defaultValue={type}><option value="">Todos os tipos</option>{opportunityTypes.map(v=><option value={v} key={v}>{labels[v]}</option>)}</select><button className="btn primary" type="submit">Pesquisar</button></form>
  {(q||type)&&<SaveSearchButton entityType="opportunities" title={["Oportunidades",q,labels[type]||type].filter(Boolean).join(" · ")} filters={{q,type}} nextPath={"/oportunidades?"+new URLSearchParams({q,type}).toString()} />}
  <div className="opportunities-summary"><strong>{opportunities.length} oportunidade{opportunities.length===1?"":"s"}</strong><span>{type?labels[type]||type:"Todas as categorias"}{q?" · pesquisa: "+q:""}</span></div>
  {opportunities.length?<section className="opportunity-category-sections"><div className="opportunity-grid">{opportunities.map((item:any,index:number)=><Fragment key={item.id}><Link href={"/oportunidades/"+item.slug} className="opportunity-card opportunity-card-new"><div className="opportunity-label">{opportunityTypeIcon(item.type)} {labels[item.type]||item.type}</div><h3>{item.title}</h3><p>{item.description||"Consulte as condições e instruções para participar."}</p><div className="opportunity-result-bottom"><span>{item.organization||"Organização não indicada"}</span><span>{item.closes_at?"Até "+dateLabel(item.closes_at):"Prazo não indicado"}</span></div><strong className="opportunity-card-action">Ver oportunidade →</strong></Link>{index===Math.min(5,opportunities.length-1)?<div className="opportunities-infeed-ad"><PublicAd surface="OPPORTUNITIES" slot="INFEED" context={{query:q,type,placement:"infeed"}} interests={[q,type,"infeed"].filter(Boolean)} /></div>:null}</Fragment>)}</div></section>:<section className="opportunity-no-results"><span>○</span><h2>Nenhuma oportunidade encontrada.</h2><p>Tente outro termo ou explore todas as categorias.</p><Link href="/oportunidades" className="btn">Limpar pesquisa</Link></section>}
 </div>
 <style>{`
 .opportunities-hub{background:var(--color-surface-soft)}.opportunity-feedback{margin:12px 0;padding:13px 16px;border:1px solid var(--color-border);border-radius:10px;background:var(--color-surface);color:var(--color-text);font-size:var(--font-size-sm)}.opportunities-hero{display:grid;grid-template-columns:minmax(0,1fr) 300px;gap:30px;align-items:end;margin-bottom:25px}.opportunities-hero h1{margin:12px 0}.opportunities-hero p{max-width:700px;font-size:var(--text-lead);line-height:1.6;color:var(--color-text-muted);margin:0}.opportunities-definition{background:#142c29;color:var(--color-white);border-radius:16px;padding:20px}.opportunities-definition span{font-size:12px;letter-spacing:.13em;color:#a9cbc5;font-weight:700}.opportunities-definition strong{display:block;font-size:var(--text-figure);line-height:1.2;margin:10px 0}.opportunities-definition small{color:#bfd0cc;line-height:1.45}.opportunities-filter{display:grid;grid-template-columns:minmax(0,1fr) 245px auto;gap:8px;background:var(--color-surface);border:1px solid var(--color-border);border-radius:16px;padding:8px;margin-bottom:16px}.opportunity-search{display:flex;align-items:center;gap:8px;padding:0 12px;border:1px solid var(--color-border);border-radius:10px}.opportunity-search span{font-size:var(--text-figure);color:var(--color-brand)}.opportunity-search input{border:0;outline:0;width:100%;padding:12px 0;background:transparent}.opportunities-summary{display:flex;justify-content:space-between;gap:15px;margin:18px 2px 12px;color:var(--color-text-muted);font-size:12px}.opportunities-summary strong{color:var(--color-text);font-size:var(--font-size-sm)}.opportunity-card-new{position:relative;padding:22px;min-height:255px}.opportunity-card-new h3{font-size:var(--text-card)}.opportunity-card-action{margin-top:auto;padding-top:14px;color:var(--color-brand);font-size:12px}.opportunity-no-results{background:var(--color-surface);border:1px solid var(--color-border);border-radius:16px;text-align:center;padding:var(--section-space) 25px}.opportunity-no-results>span{font-size:var(--text-figure);color:var(--color-brand)}.opportunity-no-results h2{margin:10px 0 5px}.opportunity-no-results p{color:var(--color-text-muted);margin-bottom:18px}
 @media(max-width:800px){.opportunities-hero{grid-template-columns:1fr}.opportunities-filter{grid-template-columns:1fr}.opportunities-filter .btn{width:100%}}
 `}</style>
 </main>
}
