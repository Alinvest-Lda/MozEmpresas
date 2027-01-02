import { ProfessionalCard } from "@/components/professional-card";
import professionals from "@/components/professionals.module.css";
import { findMatchingProfessionals } from "@/lib/network/public-professionals";
import Link from "next/link";
import { notFound } from "next/navigation";
import type { Metadata } from "next";
import { FavoriteButton } from "@/components/save-to-mozempresas";
import { TrackedLink, TrackPageView } from "@/components/platform-tracking";
import { createClient } from "@/lib/supabase/server";
import { createOrder } from "@/lib/commerce/actions";
import { createSignedStorageUrlMap } from "@/lib/storage/signed-attachments";

export async function generateMetadata({params}:{params:Promise<{id:string}>}):Promise<Metadata>{
  const {id}=await params;
  try{
    const s=await createClient();
    const {data}=await s.from("listings").select("title,description,location,type").eq("id",id).eq("status","PUBLISHED").maybeSingle();
    if(!data)return {title:"Oferta | MozEmpresas"};
    const description=[data.description,data.location].filter(Boolean).join(" · ").slice(0,160);
    const url=`${process.env.NEXT_PUBLIC_SITE_URL||"https://moz-empresas.vercel.app"}/marketplace/${id}`;
    return {title:`${data.title} | MozEmpresas`,description,alternates:{canonical:url},openGraph:{title:`${data.title} | MozEmpresas`,description,url,type:"article"}};
  }catch{return {title:"Oferta | MozEmpresas"}}
}

export default async function ListingPage({params}:{params:Promise<{id:string}>}) {
  const {id}=await params; const supabase=await createClient();
  const { data: claimsData } = await supabase.auth.getClaims();
  const userId = typeof claimsData?.claims?.sub === "string" ? claimsData.claims.sub : null;
  let buyerBusinesses: { id: string; name: string }[] = [];
  if (userId) {
    const [{ data: ownedBusinesses }, { data: memberships }] = await Promise.all([
      supabase.from("businesses").select("id,name").eq("owner_id", userId).is("archived_at", null).order("name"),
      supabase.from("business_members").select("business_id,role").eq("user_id", userId).in("role", ["owner", "admin", "operator"]),
    ]);
    const memberIds = [...new Set((memberships ?? []).map((membership) => membership.business_id))];
    const { data: memberBusinesses } = memberIds.length
      ? await supabase.from("businesses").select("id,name").in("id", memberIds).is("archived_at", null).order("name")
      : { data: [] as { id: string; name: string }[] };
    buyerBusinesses = [
      ...(ownedBusinesses ?? []),
      ...(memberBusinesses ?? []).filter((business) => !(ownedBusinesses ?? []).some((owned) => owned.id === business.id)),
    ];
  }
  const {data:item}=await supabase.from("listings").select("id,title,slug,description,type,status,price,currency,location,skills,business_id,created_at").eq("id",id).eq("status","PUBLISHED").maybeSingle();
  if(!item) notFound();
  const { data: attachments } = await supabase.from("listing_attachments").select("id,file_name,mime_type,size_bytes,kind,storage_path,created_at").eq("listing_id", id).order("created_at", { ascending: true });
  const signedUrls = await createSignedStorageUrlMap(supabase, "listing-media", (attachments ?? []).map((file) => file.storage_path));
  const media = (attachments ?? []).flatMap((file) => {
    const url = signedUrls.get(file.storage_path);
    return url ? [{ ...file, url }] : [];
  });
  let business=null;
  if(item.business_id){const {data}=await supabase.from("businesses").select("id,name,slug,location,phone,email,website").eq("id",item.business_id).maybeSingle();business=data;}
  const skills: string[] = item.skills ?? [];
  const [people, { data: opportunities }] = await Promise.all([
    business ? findMatchingProfessionals(supabase, skills, business.id, 3) : Promise.resolve([]),
    skills.length
      ? supabase.from("opportunities").select("id,title,slug,organization,location").eq("status", "PUBLISHED").overlaps("skills", skills)
        .or(`closes_at.is.null,closes_at.gt.${new Date().toISOString()}`).order("created_at", { ascending: false }).limit(3)
      : Promise.resolve({ data: [] as { id: string; title: string; slug: string; organization: string | null; location: string | null }[] }),
  ]);
  return <main className="page"><TrackPageView entityType="listing" entityId={item.id} source="marketplace_detail"/><div className="container">
    <Link href="/marketplace" className="muted">← Voltar ao marketplace</Link>
    <div className="detail-grid"><article className="card detail-card">
      <div className="listing-top"><span className="tag">{item.type==="PRODUCT"?"Produto":"Serviço"}</span><span className="status-dot">Publicado</span></div>
      <h1>{item.title}</h1><p className="detail-description">{item.description}</p>
      <FavoriteButton entityType="listing" entityId={item.id} title={item.title} href={"/marketplace/"+item.id} />
      {media.filter((file) => file.kind === "IMAGE").length > 0 && <div className="listing-media-grid">{media.filter((file) => file.kind === "IMAGE").map((file) => <a href={file.url} target="_blank" rel="noreferrer" key={file.id}><img src={file.url} alt={file.file_name} /></a>)}</div>}
      <div className="detail-price">{item.price!=null ? item.price+" "+(item.currency||"MZN") : "Sob consulta"}</div>
      <TrackedLink eventType="WHATSAPP_SHARE" entityType="listing" entityId={item.id} source="whatsapp" href={"https://wa.me/?text="+encodeURIComponent(item.title+" — "+(process.env.NEXT_PUBLIC_SITE_URL||"https://moz-empresas.vercel.app")+"/marketplace/"+item.id)} target="_blank" rel="noreferrer" className="btn">Partilhar no WhatsApp</TrackedLink>
      {item.location&&<p className="muted" style={{marginTop:12}}>Disponível em {item.location}</p>}
    </article>
    <aside className="card"><span className="eyebrow">Fornecedor</span><h3>{business?.name||"Empresa participante"}</h3>
      {business?.location&&<p className="muted">{business.location}</p>}
      {business?.slug&&<Link href={"/empresas/"+business.slug} className="btn primary full">Ver empresa</Link>}
      {business?.phone&&<TrackedLink eventType="CONTACT_CLICK" entityType="listing" entityId={item.id} source="phone" href={"tel:"+business.phone} className="btn full" >Contactar por telefone</TrackedLink>}
      {business?.email&&<TrackedLink eventType="CONTACT_CLICK" entityType="listing" entityId={item.id} source="email" href={"mailto:"+business.email} className="btn full" >Enviar email</TrackedLink>}
      <div className="detail-action-panel">
        <span className="eyebrow">Contactar fornecedor</span>
        <h3 style={{margin:"5px 0 7px"}}>Diga ao fornecedor o que procura.</h3>
        <p className="muted">O seu pedido cria um contacto comercial. Não há pagamento dentro do MozEmpresas; a empresa fornecedora responderá para dar seguimento à negociação.</p>
        {userId ? <form action={createOrder} className="detail-action-form">
          <input type="hidden" name="listing_id" value={item.id} />
          {buyerBusinesses.length > 0 && <label className="field-label">Empresa compradora<select name="buyer_business_id" defaultValue=""><option value="">Pedido em nome individual</option>{buyerBusinesses.map((business) => <option value={business.id} key={business.id}>{business.name}</option>)}</select></label>}
          <label className="field-label">Quantidade<input type="number" name="quantity" min="1" step="1" defaultValue="1" /></label>
          <label className="field-label">Mensagem<textarea name="notes" rows={5} placeholder="Ex.: Temos interesse nesta solução para 20 colaboradores. Gostaríamos de receber disponibilidade, prazo e condições comerciais." required /></label>
          <button className="btn primary full" type="submit">Enviar pedido de contacto →</button>
        </form> : <Link href={"/login?next="+encodeURIComponent("/marketplace/"+item.id)} className="btn primary full">Entrar para contactar o fornecedor →</Link>}
      </div>
    </aside></div>
    {skills.length ? <section className="detail-section"><span className="eyebrow">Competências envolvidas</span><h2>O que esta oferta exige</h2><div className={professionals.skills}>{skills.map((skill) => <Link key={skill} href={"/profissionais?q=" + encodeURIComponent(skill)}>{skill}</Link>)}</div></section> : null}
    {people.length ? <section className="detail-section"><span className="eyebrow">Pessoas do fornecedor</span><h2>Com quem pode tratar</h2><div className={professionals.grid}>{people.map((person) => <ProfessionalCard person={person} key={person.user_id} />)}</div></section> : null}
    {opportunities?.length ? <section className="detail-section"><span className="eyebrow">Oportunidades</span><h2>Oportunidades nesta área</h2><div className={professionals.links}>{opportunities.map((entry) => <Link href={"/oportunidades/" + entry.slug} key={entry.id}><strong>{entry.title}</strong><small>{[entry.organization, entry.location].filter(Boolean).join(" · ")}</small></Link>)}</div></section> : null}
    <section className="detail-section"><span className="eyebrow">Materiais da oferta</span><h2>Ficheiros disponibilizados</h2>{media.filter((file) => file.kind === "DOCUMENT").length ? <div className="attachment-list">{media.filter((file) => file.kind === "DOCUMENT").map((file) => <a href={file.url} target="_blank" rel="noreferrer" key={file.id}><strong>{file.file_name}</strong><span>{file.mime_type} · {Math.ceil(file.size_bytes / 1024)} KB</span></a>)}</div> : <p className="muted">Não foram disponibilizados documentos para esta oferta.</p>}</section>
    <section className="detail-section"><span className="eyebrow">Sobre a oferta</span><h2>Informação da publicação</h2><div className="meta"><span className="tag">{item.type==="PRODUCT"?"Produto":"Serviço"}</span>{item.location&&<span className="tag">{item.location}</span>}<span className="tag">Publicado em {new Date(item.created_at).toLocaleDateString("pt-MZ")}</span></div></section>
  </div><style>{`
      .listing-media-grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:10px;margin-top:24px}.listing-media-grid a{display:block;aspect-ratio:4/3;border-radius:16px;overflow:hidden;background:var(--color-surface-muted)}.listing-media-grid img{width:100%;height:100%;object-fit:cover}.detail-action-form{display:grid;gap:10px;margin-top:14px}.field-label{display:grid;gap:6px;font-size:12px;font-weight:700;color:var(--color-text)}.field-label input,.field-label select,.field-label textarea{width:100%;box-sizing:border-box}.attachment-list{display:grid;gap:9px}.attachment-list a{display:flex;justify-content:space-between;gap:15px;padding:13px 15px;border:1px solid var(--color-border);border-radius:10px;text-decoration:none;color:inherit}.attachment-list span{color:var(--color-text-muted);font-size:12px}@media(max-width:700px){.listing-media-grid{grid-template-columns:1fr 1fr}.attachment-list a{display:grid}}`}</style></main>;
}