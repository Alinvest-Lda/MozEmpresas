import { ProfessionalCard } from "@/components/professional-card";
import { findMatchingProfessionals } from "@/lib/network/public-professionals";
import professionals from "@/components/professionals.module.css";
import Link from"next/link";
import{notFound}from"next/navigation";
import{createClient}from"@/lib/supabase/server";
import{allOpportunityTypeLabels as labels,applicationStatusLabels,opportunityTypeIcon}from"@/lib/opportunities/types";
import{createSignedStorageUrlMap}from"@/lib/storage/signed-attachments";
import{applyToOpportunity}from"@/lib/opportunities/actions";
import type{Metadata}from"next";
import{FavoriteButton}from"@/components/save-to-mozempresas";
import{TrackedLink,TrackPageView}from"@/components/platform-tracking";

function dateLabel(value:string|null){return value?new Date(value).toLocaleDateString("pt-MZ",{day:"2-digit",month:"long",year:"numeric"}):"Não indicado"}

export async function generateMetadata({params}:{params:Promise<{slug:string}>}):Promise<Metadata>{
 const{slug}=await params;
 try{
  const s=await createClient();
  const{data}=await s.from("opportunities").select("title,description,organization,location,closes_at").eq("slug",slug).eq("status","PUBLISHED").maybeSingle();
  if(!data)return{title:"Oportunidade | MozEmpresas"};
  const description=[data.description,data.organization,data.location].filter(Boolean).join(" · ").slice(0,160);
  const url=`${process.env.NEXT_PUBLIC_SITE_URL||"https://moz-empresas.vercel.app"}/oportunidades/${slug}`;
  return{title:`${data.title} | MozEmpresas`,description,alternates:{canonical:url},openGraph:{title:`${data.title} | MozEmpresas`,description,url,type:"article"}};
 }catch{return{title:"Oportunidade | MozEmpresas"}}
}

export default async function OpportunityDetail({params,searchParams}:{params:Promise<{slug:string}>;searchParams?:Promise<{application?:string}>}){
 const{slug}=await params;const query=searchParams?await searchParams:{};const supabase=await createClient();const{data:claimsData}=await supabase.auth.getClaims();const userId=claimsData?.claims?.sub||null;
 const{data:item}=await supabase.from("opportunities").select("id,title,slug,type,status,description,organization,location,opens_at,closes_at,requirements,skills,created_at").eq("slug",slug).eq("status","PUBLISHED").maybeSingle();
 if(!item||!labels[item.type])notFound();
 const[{data:application},{data:businesses},{data:attachments}]=await Promise.all([
  userId?supabase.from("opportunity_applications").select("status").eq("opportunity_id",item.id).eq("applicant_user_id",userId).maybeSingle():Promise.resolve({data:null}),
  userId?supabase.from("businesses").select("id,name").eq("owner_id",userId).order("name"):Promise.resolve({data:[]}),
  supabase.from("publication_attachments").select("id,file_name,mime_type,storage_path,kind").eq("resource_type","OPPORTUNITY").eq("resource_id",item.id).order("created_at")
 ]);
 const skills:string[]=item.skills??[];
 const[people,{data:offers},{data:mine}]=await Promise.all([
  skills.length?findMatchingProfessionals(supabase,skills,null,4):Promise.resolve([]),
  skills.length?supabase.from("listings").select("id,title,type,location,businesses(name)").eq("status","PUBLISHED").overlaps("skills",skills).order("created_at",{ascending:false}).limit(4):Promise.resolve({data:[] as any[]}),
  userId&&skills.length?supabase.from("professional_profiles").select("skills").eq("user_id",userId).maybeSingle():Promise.resolve({data:null})
 ]);
 const own=new Set(((mine?.skills??[]) as string[]).map(skill=>skill.toLowerCase()));const fits=skills.filter(skill=>own.has(skill.toLowerCase()));
 const signedUrls=await createSignedStorageUrlMap(supabase,"publication-media",(attachments??[]).map((file:any)=>file.storage_path));
 const signedAttachments=(attachments??[]).flatMap((file:any)=>{const url=signedUrls.get(file.storage_path);return url?[{...file,url}]:[]});
 const now=Date.now();const opensAt=item.opens_at?new Date(item.opens_at):null;const deadline=item.closes_at?new Date(item.closes_at):null;const notOpenYet=Boolean(opensAt&&opensAt.getTime()>now);const isClosed=Boolean(deadline&&deadline.getTime()<now);
 const canEditApplication=application?.status==="SUBMITTED";
 const actionLabel=item.type==="FUNDING"?"Apresentar interesse / candidatura":item.type==="PARTNERSHIP"?"Contactar para cooperação":item.type==="EXPRESSION_OF_INTEREST"?"Manifestar interesse":item.type==="AWARD_SCHOLARSHIP"?"Candidatar-se":"Participar / candidatar-se";

 return <><main className="opportunity-detail-page opportunity-detail-new"><TrackPageView entityType="opportunity" entityId={item.id} source="opportunity_detail"/><div className="container">
  <Link href="/oportunidades" className="opportunity-back">← Voltar às oportunidades</Link>
  {query.application==="submitted"&&<div className="opportunity-feedback" role="status">A sua participação foi registada. Pode regressar a esta página para actualizar a nota enviada.</div>}
  <section className="opportunity-detail-hero">
   <div className="opportunity-detail-main">
    <div className="opportunity-detail-tags"><span className="opportunity-pill">{opportunityTypeIcon(item.type)} {labels[item.type]}</span>{item.location&&<span className="detail-neutral-tag">⌖ {item.location}</span>}</div>
    <h1>{item.title}</h1><p>{item.description}</p>
    <div className="opportunity-detail-source"><span>Publicado por</span><strong>{item.organization||"Organização não indicada"}</strong></div>
   </div>
   <aside className="opportunity-deadline-card opportunity-action-card">
    <span>{item.closes_at?"Prazo para participação":"Participação"}</span><strong>{dateLabel(item.closes_at)}</strong>{deadline&&<small>Encerra {deadline.toLocaleDateString("pt-MZ",{weekday:"long"})}</small>}
    {notOpenYet?<p className="notice">As candidaturas abrem em {dateLabel(item.opens_at)}.</p>:isClosed?<p className="notice">O prazo de participação terminou.</p>:application&&!canEditApplication?<p className="notice">A sua participação já está em acompanhamento. O estado actual é {applicationStatusLabels[application.status]??application.status}. Não é possível alterar a nota nesta fase.</p>:userId?<form action={applyToOpportunity} className="detail-action-form"><input type="hidden" name="opportunity_id" value={item.id}/><input type="hidden" name="slug" value={item.slug}/>{businesses?.length?<label className="field-label">Responder em nome de<select name="business_id" defaultValue=""><option value="">Minha conta</option>{businesses.map((business:any)=><option value={business.id} key={business.id}>{business.name}</option>)}</select></label>:null}<textarea name="cover_note" rows={4} maxLength={5000} placeholder={actionLabel+" — acrescente uma nota breve (opcional)."} aria-label="Mensagem de participação"/><small>Ao enviar, o seu nome, o email da conta e os contactos da empresa escolhida ficam visíveis para a entidade publicadora.</small><button className="btn primary full" type="submit">{canEditApplication?"Actualizar participação →":actionLabel+" →"}</button></form>:<Link href={"/login?next=/oportunidades/"+encodeURIComponent(slug)} className="btn primary full">Entrar para participar</Link>}
   </aside>
  </section>
  <div className="opportunity-detail-layout"><article>
   <section className="opportunity-detail-section"><span className="eyebrow">A oportunidade</span><h2>O que está a ser disponibilizado.</h2><p className="opportunity-detail-longtext">{item.description}</p></section>
   <section className="opportunity-detail-section"><span className="eyebrow">Elegibilidade e condições</span><h2>Quem pode participar.</h2><div className="opportunity-requirements"><p>{item.requirements||"A entidade publicadora não indicou requisitos adicionais. Consulte as instruções oficiais antes de participar."}</p></div>{item.skills?.length?<><h3>Competências procuradas</h3><div className={professionals.skills}>{item.skills.map((skill:string)=><Link key={skill} href={"/profissionais?q="+encodeURIComponent(skill)}>{skill}</Link>)}</div>{userId?<p className="muted">{fits.length?`O seu perfil tem ${fits.length} de ${skills.length}: ${fits.join(", ")}.`:"O seu perfil ainda não indica nenhuma destas competências."} {fits.length<skills.length?<Link href="/dashboard/rede#perfil">Actualizar o perfil</Link>:null}</p>:null}</>:null}</section>
   {people.length?<section className="opportunity-detail-section"><span className="eyebrow">Profissionais</span><h2>Quem tem estas competências.</h2><div className={professionals.pair}>{people.map(person=><ProfessionalCard person={person} key={person.user_id}/>)}</div></section>:null}
   {offers?.length?<section className="opportunity-detail-section"><span className="eyebrow">Empresas</span><h2>Ofertas que podem apoiar a participação.</h2><div className={professionals.links}>{offers.map((offer:any)=><Link href={"/marketplace/"+offer.id} key={offer.id}><strong>{offer.title}</strong><small>{[offer.businesses?.name,offer.type==="PRODUCT"?"Produto":"Serviço",offer.location].filter(Boolean).join(" · ")}</small></Link>)}</div></section>:null}
   <section className="opportunity-detail-section"><span className="eyebrow">Calendário</span><div className="opportunity-calendar"><div><span>Abertura</span><strong>{dateLabel(item.opens_at)}</strong></div><div><span>Encerramento</span><strong>{dateLabel(item.closes_at)}</strong></div></div></section>
   <section className="opportunity-detail-section"><span className="eyebrow">Documentos</span><h2>Materiais da entidade.</h2>{signedAttachments.length?<div className="publication-attachments">{signedAttachments.map((file:any)=><a className="publication-attachment" href={file.url} target="_blank" rel="noreferrer" key={file.id}>{file.kind==="IMAGE"?"Imagem":"Documento"} · {file.file_name}</a>)}</div>:<p className="opportunity-detail-longtext">Não foram anexados documentos a esta oportunidade.</p>}</section>
  </article><aside className="opportunity-detail-sidebar">
   <div className="opportunity-side-card"><span className="eyebrow">Participação</span><h3>{application?"A sua participação está registada.":notOpenYet?"As candidaturas ainda não abriram.":isClosed?"O prazo desta oportunidade terminou.":"O próximo passo é participar."}</h3><p>{application?"Pode acompanhar o estado da sua participação em «As minhas candidaturas».":notOpenYet?"Consulte as condições e regresse quando o período de participação começar.":isClosed?"Esta oportunidade já não aceita novas participações.":"Leia as condições, prepare os documentos necessários e envie a sua participação através do processo indicado pela entidade."}</p>{application&&<div className="notice">Estado: {applicationStatusLabels[application.status]??application.status}</div>}{application&&<Link href="/dashboard/candidaturas" className="btn primary full">Ver as minhas candidaturas</Link>}</div>
   <div className="opportunity-side-card"><span className="eyebrow">Guardar e partilhar</span><h3>Regresse a esta oportunidade quando precisar.</h3><FavoriteButton entityType="opportunity" entityId={item.id} title={item.title} href={"/oportunidades/"+item.slug}/><TrackedLink eventType="WHATSAPP_SHARE" entityType="opportunity" entityId={item.id} source="whatsapp" className="btn full" href={"https://wa.me/?text="+encodeURIComponent(item.title+" — "+(process.env.NEXT_PUBLIC_SITE_URL||"https://moz-empresas.vercel.app")+"/oportunidades/"+item.slug)} target="_blank" rel="noreferrer">Partilhar no WhatsApp</TrackedLink></div>
   <div className="opportunity-side-card"><span className="eyebrow">Preparar a participação</span><h3>Encontre quem o pode ajudar.</h3><p>Procure profissionais e empresas com experiência nesta área.</p><Link href="/profissionais" className="btn full">Explorar profissionais</Link><Link href="/empresas" className="btn full">Explorar empresas</Link></div>
   <div className="opportunity-side-card muted-side"><span className="eyebrow">Nota de confiança</span><p>O MozEmpresas apresenta informação publicada pela entidade responsável. Confirme sempre os termos e canais oficiais antes de enviar documentos, dinheiro ou informação sensível.</p></div>
  </aside></div>
 </div></main><style>{`
 .opportunity-detail-new{background:var(--color-surface-soft);padding-bottom:var(--section-space)}.opportunity-feedback{margin:14px 0;padding:13px 16px;border:1px solid var(--color-border);border-radius:10px;background:var(--color-surface);color:var(--color-text);font-size:var(--font-size-sm)}.opportunity-detail-main{min-width:0}.opportunity-action-card{box-shadow:0 12px 35px rgba(20,44,41,.08)}.opportunity-action-card .detail-action-form{display:grid;gap:9px;margin-top:14px}.opportunity-action-card textarea{width:100%;box-sizing:border-box;resize:vertical}.opportunity-action-card select{width:100%;box-sizing:border-box}.opportunity-detail-new .opportunity-detail-section{background:var(--color-surface);border:1px solid var(--color-border);border-radius:16px;padding:25px;margin-bottom:12px}.opportunity-detail-new .opportunity-detail-section h2{letter-spacing:-.035em}.opportunity-detail-new .opportunity-side-card{background:var(--color-surface);border:1px solid var(--color-border);border-radius:16px;padding:20px;margin-bottom:12px}.opportunity-detail-new .opportunity-pill{background:var(--color-surface-muted);color:var(--color-brand);border:0}.opportunity-detail-new .detail-neutral-tag{background:var(--color-surface-muted);border:0}.opportunity-detail-new .opportunity-calendar{display:grid;grid-template-columns:1fr 1fr;gap:10px}.opportunity-detail-new .opportunity-calendar div{background:var(--color-surface-soft);border-radius:10px;padding:15px;display:grid;gap:5px}.opportunity-detail-new .opportunity-calendar span{font-size:12px;text-transform:uppercase;letter-spacing:.06em;color:var(--color-text-muted);font-weight:700}.opportunity-detail-new .opportunity-calendar strong{font-size:var(--font-size-sm)}.opportunity-detail-new .publication-attachment{display:block;padding:12px;border:1px solid var(--color-border);border-radius:10px;margin-top:8px;font-size:12px;color:var(--color-brand);font-weight:700}@media(max-width:650px){.opportunity-detail-new .opportunity-calendar{grid-template-columns:1fr}}
 `}</style></>
}
