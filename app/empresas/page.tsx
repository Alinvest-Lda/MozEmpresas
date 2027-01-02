import { NavIcon } from "@/components/nav-icon";
import Link from "next/link";
import { Fragment } from "react";
import { createClient } from "@/lib/supabase/server";
import { publicTagKeys, publicTagLabels } from "@/lib/businesses/trust";
import { PublicAd } from "@/components/public-ad";
import { SaveSearchButton } from "@/components/save-to-mozempresas";

type BusinessRecord = {
  id: string;
  name: string;
  slug: string;
  description: string | null;
  location: string | null;
  logo_url: string | null;
  cover_url: string | null;
  category_id: string | null;
};

type Business = BusinessRecord & {
  portfolio: { image_url: string; title: string | null }[];
  specialTags: string[];
};

type Category = {
  id: string;
  name: string;
  slug: string;
};

export default async function Empresas({
  searchParams,
}: {
  searchParams: Promise<{ q?: string; location?: string; category?: string; page?: string }>;
}) {
  const params = await searchParams;
  const q = params.q?.trim() || "";
  const location = params.location?.trim() || "";
  const category = params.category?.trim() || "";
  const pageSize = 24;
  const parsedPage = Number.parseInt(params.page || "1", 10);
  const currentPage = Number.isFinite(parsedPage) && parsedPage > 0 ? parsedPage : 1;

  let data: Business[] = [];
  let categories: Category[] = [];
  let error = false;
  let totalResults = 0;

  try {
    const supabase = await createClient();
    const categoryResult = await supabase
      .from("business_categories")
      .select("id,name,slug")
      .order("name")
      .limit(24);

    categories = (categoryResult.data ?? []) as Category[];
    error = error || Boolean(categoryResult.error);



    let query = supabase
      .from("businesses")
      .select("id,name,slug,description,location,logo_url,cover_url,category_id", { count: "exact" })
      .eq("is_public", true)
      .is("archived_at", null)
      .order("name")
      .range((currentPage - 1) * pageSize, currentPage * pageSize - 1);

    if (q) {
      const safe = q
        .replace(/[%_,()']/g, " ")
        .replace(/\s+/g, " ")
        .trim();

      if (safe) {
        // A directory search also discovers companies through their published products/services.
        const { data: matchingListings } = await supabase
          .from("listings")
          .select("business_id")
          .eq("status", "PUBLISHED")
          .or(`title.ilike.%${safe}%,description.ilike.%${safe}%`)
          .limit(100);

        const listingBusinessIds = [...new Set((matchingListings ?? []).map((item) => item.business_id).filter(Boolean))];
        const clauses = [`name.ilike.%${safe}%`, `description.ilike.%${safe}%`];
        if (listingBusinessIds.length) clauses.push(`id.in.(${listingBusinessIds.join(",")})`);
        query = query.or(clauses.join(","));
      }
    }

    if (location) {
      query = query.ilike("location", `%${location}%`);
    }

    if (category) {
      query = query.eq("category_id", category);
    }

    const result = await query;
    const records = (result.data ?? []) as BusinessRecord[];
    totalResults = result.count ?? records.length;
    error = error || Boolean(result.error);
    if (records.length) {
      const ids=records.map((item)=>item.id);
      const [{data:media},{data:tagRows}]=await Promise.all([
        supabase.from("business_portfolio_media").select("business_id,image_url,title,sort_order").in("business_id",ids).order("sort_order"),
        supabase.from("business_special_tags").select("business_id,tag_key").in("business_id",ids).eq("status","active").or("expires_at.is.null,expires_at.gt."+new Date().toISOString()).in("tag_key",publicTagKeys),
      ]);
      const byBusiness=new Map<string,{image_url:string;title:string|null}[]>();
      (media??[]).forEach((item)=>{const list=byBusiness.get(item.business_id)??[]; if(list.length<5) list.push({image_url:item.image_url,title:item.title}); byBusiness.set(item.business_id,list);});
      const tagsByBusiness=new Map<string,string[]>();
      (tagRows??[]).forEach((tag)=>tagsByBusiness.set(tag.business_id,[...(tagsByBusiness.get(tag.business_id)??[]),tag.tag_key]));
      data=records.map((item)=>({...item,portfolio:byBusiness.get(item.id)??[],specialTags:tagsByBusiness.get(item.id)??[]}));
    } else {
      data = [];
    }
  } catch {
    error = true;
  }

  const hasFilters = Boolean(q || location || category);
  const resultLabel = totalResults === 1 ? "empresa encontrada" : "empresas encontradas";
  const totalPages = Math.max(1, Math.ceil(totalResults / pageSize));
  const pageHref = (page: number) => {
    const next = new URLSearchParams();
    if (q) next.set("q", q);
    if (location) next.set("location", location);
    if (category) next.set("category", category);
    if (page > 1) next.set("page", String(page));
    const queryString = next.toString();
    return "/empresas" + (queryString ? "?" + queryString : "");
  };

  return (
    <main className="directory-page">
      <div className="container">
        <section className="directory-hero">
          <div className="directory-hero-copy">
            <span className="eyebrow">Directório empresarial de Moçambique</span>
            <h1>Encontre a empresa certa para o que precisa.</h1>
            <p>
              Pesquise empresas, fornecedores e prestadores de serviços por nome,
              actividade ou localização. Abra um perfil para conhecer a empresa e
              encontrar os seus contactos.
            </p>
          </div>

          <div className="directory-search-panel">
            <form className="directory-search" action="/empresas">
              <label className="directory-search-field directory-search-keyword">
                <span>O que procura?</span>
                <div>
                  <b aria-hidden="true"><NavIcon name="search" /></b>
                  <input
                    name="q"
                    defaultValue={q}
                    placeholder="Empresa, actividade, produto ou serviço"
                    aria-label="Empresa, actividade, produto ou serviço"
                  />
                </div>
              </label>
              <label className="directory-search-field">
                <span>Onde?</span>
                <div>
                  <b aria-hidden="true"><NavIcon name="pin" /></b>
                  <input
                    name="location"
                    defaultValue={location}
                    placeholder="Província ou localização"
                    aria-label="Província ou localização"
                  />
                </div>
              </label>
              <label className="directory-search-field directory-search-category">
                <span>Actividade</span>
                <div>
                  <b aria-hidden="true"><NavIcon name="list" /></b>
                  <select name="category" defaultValue={category} aria-label="Actividade">
                    <option value="">Todas as actividades</option>
                    {categories.map((item) => (
                      <option value={item.id} key={item.id}>{item.name}</option>
                    ))}
                  </select>
                </div>
              </label>
              <button className="btn primary directory-search-button">Pesquisar</button>
            </form>
            {hasFilters && (
              <Link href="/empresas" className="directory-clear">
                Limpar pesquisa
              </Link>
            )}
            {hasFilters && <SaveSearchButton entityType="businesses" title={["Empresas", q, location].filter(Boolean).join(" · ")} filters={{q, location, category}} nextPath={"/empresas" + (new URLSearchParams({q,location,category}).toString() ? "?" + new URLSearchParams({q,location,category}).toString() : "")} />}
          </div>
        </section>

        <PublicAd surface="DIRECTORY" slot="BILLBOARD" context={{query:q,location,category}} interests={[q,category].filter(Boolean)} />

        <section className="directory-featured">
          <div className="directory-section-head">
            <div>
              <span className="eyebrow">Publicidade empresarial</span>
              <h2>Empresas em destaque</h2>
            </div>
            <span className="directory-section-note">Posições patrocinadas</span>
          </div>
          <PublicAd surface="DIRECTORY" slot="FEATURED" context={{query:q,location,category}} interests={[q,category].filter(Boolean)} />
        </section>
        <section className="directory-context-ad" aria-label="Publicidade contextual">
          <PublicAd surface="DIRECTORY" slot="CONTEXT" context={{query:q,location,category,placement:"context"}} interests={[q,category,"context"].filter(Boolean)} />
        </section>

        <section className="directory-results">
          <div className="directory-results-head">
            <div>
              <span className="eyebrow">{hasFilters ? "Resultados da pesquisa" : "Directório empresarial"}</span>
              <h2>{hasFilters ? "Empresas que correspondem à sua pesquisa" : "Empresas disponíveis no directório"}</h2>
            </div>
            <div className="directory-results-summary">
              <strong>{totalResults}</strong>
              <span>{resultLabel}</span>
            </div>
          </div>

          {hasFilters && (
            <div className="directory-active-filters">
              {q && <span>Pesquisa: <b>{q}</b></span>}
              {location && <span>Localização: <b>{location}</b></span>}
              {category && (
                <span>
                  Actividade: <b>{categories.find((item) => item.id === category)?.name || "seleccionada"}</b>
                </span>
              )}
              <Link href="/empresas">× Limpar</Link>
            </div>
          )}

          {error && (
            <div className="notice">
              Algumas funções do directório estão temporariamente indisponíveis. Pode continuar a navegar pelo portal.
            </div>
          )}

          {data.length > 0 ? (
            <>
              <div className="directory-marketplace-grid">
              {data.map((business,index) => {
                const gallery = business.portfolio.length ? business.portfolio : business.cover_url ? [{ image_url: business.cover_url, title: "Imagem de capa" }] : [];
                const leadImage = gallery[0]?.image_url;
                return (
                  <Fragment key={business.id}>
                  <Link href={"/empresas/" + business.slug} className="directory-marketplace-card">
                    <div className="directory-marketplace-visual">
                      {leadImage ? <img src={leadImage} alt="" loading="lazy" /> : <div className="directory-marketplace-placeholder"><span>{business.name.charAt(0)}</span><small>Perfil empresarial</small></div>}
                      <span className="directory-marketplace-type">{categories.find((item) => item.id === business.category_id)?.name || "Empresa"}</span>
                    </div>
                    <div className="directory-marketplace-body">
                      <div className="directory-marketplace-identity">
                        <div className="directory-business-logo">
                          {business.logo_url ? <img src={business.logo_url} alt="" loading="lazy" /> : business.name.charAt(0)}
                        </div>
                        <div className="directory-marketplace-name">
                          <h3>{business.name}</h3>
                          {business.specialTags.length ? <div className="meta" aria-label="Classificações empresariais">{business.specialTags.map((tag)=><span className="tag" key={tag}>{publicTagLabels[tag]}</span>)}</div> : null}
                          {business.location && <span><NavIcon name="pin" /> {business.location}</span>}
                        </div>
                      </div>
                      <p>{business.description || "Conheça a actividade, os contactos e as ofertas desta empresa."}</p>
                      <div className="directory-marketplace-footer">
                        <span>Ver perfil</span><b aria-hidden="true">↗</b>
                      </div>
                    </div>
                  </Link>
                  {index===Math.min(5,data.length-1)?<div className="directory-infeed-ad"><PublicAd surface="DIRECTORY" slot="INFEED" context={{query:q,location,category,placement:"infeed"}} interests={[q,category,"infeed"].filter(Boolean)} /></div>:null}
                  </Fragment>
                );
              })}
            </div>
            <div className="directory-register-strip">
              <div>
                <span className="eyebrow">Para empresas</span>
                <h3>Quer dar mais visibilidade à sua empresa?</h3>
                <p>Crie o seu perfil e explore as opções de destaque e publicidade no MozEmpresas.</p>
              </div>
              <div className="directory-register-actions">
                <Link href="/registo" className="btn">Registar empresa</Link>
                <Link href="/publicidade" className="btn primary">Promover empresa →</Link>
              </div>
            </div>
            </>
          ) : error ? (
            <div className="notice">Não foi possível carregar os resultados neste momento. Tente novamente dentro de instantes.</div>
          ) : (
            <div className="directory-empty">
              <div className="directory-empty-icon"><NavIcon name="search" /></div>
              <span className="eyebrow">Pesquisa sem resultados</span>
              <h3>Não encontrámos empresas para esta pesquisa.</h3>
              <p>Experimente retirar um termo, escolher outra actividade ou usar uma localização diferente.</p>
              <div className="directory-empty-actions">
                <Link href="/empresas" className="btn">Ver todas as empresas</Link>
                <Link href="/registo" className="btn primary">Registar empresa</Link>
              </div>
            </div>
          )}

          {totalResults > 0 && totalPages > 1 && (
            <nav className="directory-pagination" aria-label="Paginação de empresas">
              <span>Página {Math.min(currentPage, totalPages)} de {totalPages}</span>
              <div>
                {currentPage > 1 && <Link href={pageHref(currentPage - 1)} className="btn">← Anterior</Link>}
                {currentPage < totalPages && <Link href={pageHref(currentPage + 1)} className="btn primary">Seguinte →</Link>}
              </div>
            </nav>
          )}
        </section>
      </div>
    </main>
  );
}
