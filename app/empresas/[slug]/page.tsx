import operations from "@/components/operations.module.css";
import Link from "next/link";
import { notFound } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { publicTagKeys, publicTagLabels } from "@/lib/businesses/trust";
import type { Metadata } from "next";
import { FavoriteButton } from "@/components/save-to-mozempresas";
import { TrackedLink, TrackPageView } from "@/components/platform-tracking";
import { ProfessionalCard } from "@/components/professional-card";
import professionals from "@/components/professionals.module.css";
import { findPublicProfessionals } from "@/lib/network/public-professionals";
import { safeHref } from "@/lib/security/safe-href";

export async function generateMetadata({ params }: { params: Promise<{ slug: string }> }): Promise<Metadata> {
  const { slug } = await params;
  try {
    const supabase = await createClient();
    const { data } = await supabase.from("businesses").select("name,description,location,logo_url").eq("slug",slug).eq("is_public",true).is("archived_at",null).maybeSingle();
    if (!data) return { title: "Empresa | MozEmpresas" };
    const description = [data.description, data.location].filter(Boolean).join(" · ").slice(0, 160) || "Conheça esta empresa, os seus produtos, serviços e contactos no MozEmpresas.";
    const safeLogo = safeHref(data.logo_url);
    const url = `${process.env.NEXT_PUBLIC_SITE_URL || "https://moz-empresas.vercel.app"}/empresas/${slug}`;
    return {
      title: `${data.name} | MozEmpresas`,
      description,
      alternates: { canonical: url },
      openGraph: { title: `${data.name} | MozEmpresas`, description, url, type: "website", images: safeLogo ? [safeLogo] : [] },
      twitter: { card: safeLogo ? "summary_large_image" : "summary", title: `${data.name} | MozEmpresas`, description, images: safeLogo ? [safeLogo] : [] },
    };
  } catch {
    return { title: "Empresa | MozEmpresas" };
  }
}

export default async function BusinessDetail({ params }: { params: Promise<{ slug: string }> }) {
  const { slug } = await params;
  let supabase;
  try {
    supabase = await createClient();
  } catch {
    notFound();
  }

  type BusinessRecord = {
    id: string;
    name: string;
    slug: string;
    description: string | null;
    location: string | null;
    phone: string | null;
    email: string | null;
    website: string | null;
    logo_url: string | null;
    cover_url: string | null;
    created_at: string;
    category_id: string | null;
  };

  const { data: rawBusiness } = await supabase
    .from("businesses")
    .select("id,name,slug,description,location,phone,email,website,logo_url,cover_url,created_at,category_id")
    .eq("slug", slug)
    .eq("is_public", true)
    .is("archived_at", null)
    .maybeSingle();

  if (!rawBusiness) notFound();
  const business = rawBusiness as unknown as BusinessRecord;
  const { data: publicTrustTags } = await supabase.from("business_special_tags").select("tag_key").eq("business_id", business.id).eq("status", "active").or("expires_at.is.null,expires_at.gt." + new Date().toISOString()).in("tag_key", publicTagKeys);
  const businessTags = (publicTrustTags ?? []).map((item) => item.tag_key);
  const safeWebsite = safeHref(business.website);
  const safeCover = safeHref(business.cover_url);
  const safeLogo = safeHref(business.logo_url);

  const { data: listings } = await supabase
    .from("listings")
    .select("id,title,description,type,price,currency")
    .eq("business_id", business.id)
    .eq("status", "PUBLISHED")
    .order("created_at", { ascending: false })
    .limit(6);

  const { people } = await findPublicProfessionals(supabase, { businessId: business.id, limit: 6 });
  const { data: portfolio } = await supabase.from("business_portfolio_media").select("id,image_url,title,sort_order").eq("business_id",business.id).order("sort_order").limit(5);
  const { data: reviews } = await supabase.from("reviews").select("rating,body,created_at").eq("resource_type","BUSINESS").eq("resource_id",business.id).is("hidden_at",null).order("created_at",{ascending:false}).limit(1000);
  const safePortfolio = (portfolio ?? []).filter(item => safeHref(item.image_url));
  const ratingCount=reviews?.length??0;
  const ratingAverage=ratingCount ? ((reviews??[]).reduce((sum,item)=>sum+item.rating,0)/ratingCount).toFixed(1) : null;
  let category: string | null = null;
  if (business.category_id) {
    const { data: categoryRow } = await supabase
      .from("business_categories")
      .select("name")
      .eq("id", business.category_id)
      .maybeSingle();
    category = (categoryRow as unknown as { name: string } | null)?.name ?? null;
  }

  return (
    <main className="page">
      <TrackPageView entityType="business" entityId={business.id} source="business_profile" />
      <div className="container">
        <Link href="/empresas" className="muted">← Voltar ao directório</Link>

        <div className="business-profile" style={{ marginTop: 18 }}>
          <section className="card business-profile-main">
            {safeCover && <img className="business-cover" src={safeCover} alt="" />}

            {(safePortfolio.length > 0 || safeCover) && <div className="business-profile-cover-strip">{safePortfolio.length ? safePortfolio.map((item)=><div key={item.id}><img src={item.image_url} alt={item.title || business.name} /></div>) : safeCover ? <div><img src={safeCover} alt="" /></div> : null}</div>}
            <div className="business-profile-head">
              <div className="avatar business-avatar">
                {safeLogo ? <img src={safeLogo} alt="" /> : business.name[0]}
              </div>
              <div>
                <span className="eyebrow">{category || "Empresa"}</span>
                <h1>{business.name}</h1>
                {businessTags.length ? <div className="meta" aria-label="Classificações empresariais">{businessTags.map((tag) => <span className="tag" key={tag}>{publicTagLabels[tag]}</span>)}</div> : null}
                <p className="muted">{business.location || "Moçambique"}</p>
                <FavoriteButton entityType="business" entityId={business.id} title={business.name} href={"/empresas/" + business.slug} />
              </div>
            </div>

            <div className="business-profile-trust">
              <span><strong>{listings?.length ?? 0}</strong> ofertas publicadas</span>
              <span><strong>{portfolio?.length ?? 0}</strong> imagens de portfólio</span>
              {ratingAverage && <span><strong>{ratingAverage}/5</strong> {ratingCount===1?"1 avaliação":ratingCount+" avaliações"}</span>}
            </div>
            <div className="meta" style={{ marginTop: 18 }}>
              {category && <span className="tag">{category}</span>}
              {business.location && <span className="tag">{business.location}</span>}
            </div>

            <div className="detail-section" style={{ paddingTop: 28 }}>
              <span className="eyebrow">Sobre a empresa</span>
              <p className="detail-description" style={{ marginTop: 10 }}>
                {business.description || "Este perfil ainda não tem uma descrição."}
              </p>
            </div>

            <div className="meta" style={{ marginTop: 20 }}>
              {business.phone && <span className="tag">{business.phone}</span>}
              {business.email && <span className="tag">{business.email}</span>}
            </div>

            {safeWebsite && (
              <a className="btn primary" style={{ marginTop: 18 }} href={safeWebsite} target="_blank" rel="noreferrer">
                Visitar website →
              </a>
            )}
          </section>

          <aside className="card business-contact">
            <span className="eyebrow">Contacto empresarial</span>
            <h3>Fale com {business.name}</h3>
            <p className="muted">Escolha o canal disponibilizado pela empresa para iniciar o contacto.</p>
            {business.phone && <TrackedLink eventType="CONTACT_CLICK" entityType="business" entityId={business.id} source="phone" className="btn primary full" href={"tel:" + business.phone}>Ligar</TrackedLink>}
            {business.email && <TrackedLink eventType="CONTACT_CLICK" entityType="business" entityId={business.id} source="email" className="btn full" href={"mailto:" + business.email}>Enviar email</TrackedLink>}
            {safeWebsite && <TrackedLink eventType="CONTACT_CLICK" entityType="business" entityId={business.id} source="website" className="btn full" href={safeWebsite} target="_blank" rel="noreferrer">Website</TrackedLink>}
            <TrackedLink eventType="WHATSAPP_SHARE" entityType="business" entityId={business.id} source="whatsapp" className="btn full" href={"https://wa.me/?text=" + encodeURIComponent(business.name + " — " + (process.env.NEXT_PUBLIC_SITE_URL || "https://moz-empresas.vercel.app") + "/empresas/" + business.slug)} target="_blank" rel="noreferrer">Partilhar no WhatsApp</TrackedLink>
            {!business.phone && !business.email && !safeWebsite && <p className="muted">A empresa ainda não disponibilizou canais directos de contacto.</p>}
            <div className="business-signup-prompt"><strong>Entre no MozEmpresas</strong><span>Guarde empresas, acompanhe ofertas e avance para compras ou contactos quando estiver pronto.</span><Link href="/registo" className="text-link">Criar conta →</Link></div>
          </aside>
        </div>

        <section className="detail-section">
          <div className="section-head">
            <div>
              <span className="eyebrow">Oferta empresarial</span>
              <h2>Produtos e serviços</h2>
            </div>
          </div>

          {listings?.length ? (
            <div className="business-offer-grid">
              {listings.map((item) => (
                <Link href={"/marketplace/" + item.id} className="business-offer-card" key={item.id}>
                  <span className="tag" style={{ width: "fit-content" }}>{item.type === "PRODUCT" ? "Produto" : "Serviço"}</span>
                  <div className="business-offer-visual">{safePortfolio.find((media)=>media.title===item.title) ? <img src={safePortfolio.find((media)=>media.title===item.title)!.image_url} alt="" /> : <span>{item.type === "PRODUCT" ? "PRODUTO" : "SERVIÇO"}</span>}</div>
                  <h3>{item.title}</h3>
                  <p>{item.description}</p>
                  <div className="listing-bottom">
                    <strong>{item.price != null ? item.price + " " + (item.currency || "MZN") : "Sob consulta"}</strong>
                    <span>Ver oferta →</span>
                  </div>
                </Link>
              ))}
            </div>
          ) : (
            <div className="empty card">
              <h3>Produtos e serviços em breve</h3>
              <p>Esta empresa ainda não publicou ofertas no Marketplace.</p>
            </div>
          )}
        </section>
        {people.length ? <section className="detail-section">
          <div className="section-head"><div><span className="eyebrow">Pessoas</span><h2>Profissionais da empresa</h2></div></div>
          <div className={professionals.grid}>{people.map((person) => <ProfessionalCard person={person} key={person.user_id} />)}</div>
        </section> : null}
        {ratingCount ? <section className="detail-section">
          <div className="section-head"><div><span className="eyebrow">Compradores</span><h2>Avaliações</h2></div></div>
          <div className={operations.list}>{(reviews ?? []).filter((review) => review.body).slice(0, 10).map((review) => <article className={operations.item} key={review.created_at}><div className={operations.itemHead}><strong>{review.rating} em 5</strong><small>{new Date(review.created_at).toLocaleDateString("pt-MZ")}</small></div><p className={operations.text}>{review.body}</p></article>)}</div>
        </section> : null}
        <section className="business-profile-next">
          <div><span className="eyebrow">Continue a descoberta</span><h2>Compare, contacte e encontre outras opções.</h2><p>O perfil é o ponto de entrada. O Marketplace permite explorar ofertas, enquanto o Directório ajuda a descobrir outras empresas.</p></div>
          <div className="business-profile-next-actions"><Link href="/marketplace" className="btn primary">Explorar ofertas</Link><Link href="/empresas" className="btn">Ver directório</Link></div>
        </section>
      </div>
    </main>
  );
}
