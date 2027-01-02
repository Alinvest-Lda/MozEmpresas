import Link from "next/link";
import { TrackedSearchForm } from "@/components/tracked-search-form";
import { findPublicProfessionals } from "@/lib/network/public-professionals";
import { parseSkills } from "@/lib/network/skills";
import { cleanSearchText } from "@/lib/search/text";
import { createClient } from "@/lib/supabase/server";

const searchTypes = ["all", "business", "listing", "opportunity", "professional", "content"] as const;
type SearchType = (typeof searchTypes)[number];

const areas: Record<Exclude<SearchType, "all">, { href: string; icon: string }> = {
  business: { href: "/empresas", icon: "E" },
  listing: { href: "/marketplace", icon: "◇" },
  opportunity: { href: "/oportunidades", icon: "↗" },
  professional: { href: "/profissionais", icon: "P" },
  content: { href: "/repositorio", icon: "▤" },
};

type Result = {
  id: string;
  type: Exclude<SearchType, "all">;
  title: string;
  description: string | null;
  meta: string | null;
  href: string;
  badge: string;
};

function resultLabel(type: SearchType) {
  return {
    all: "Tudo",
    business: "Empresas",
    listing: "Produtos e serviços",
    opportunity: "Oportunidades",
    professional: "Profissionais",
    content: "Conteúdos",
  }[type];
}

export default async function SearchPage({
  searchParams,
}: {
  searchParams: Promise<{ q?: string; tipo?: string; local?: string }>;
}) {
  const params = await searchParams;
  const q = cleanSearchText(params.q || "");
  const location = cleanSearchText(params.local || "");
  const place = `%${location}%`;
  const searching = q.length >= 2 || location.length >= 2;
  const requestedType = params.tipo as SearchType | undefined;
  const type: SearchType = requestedType && searchTypes.includes(requestedType)
    ? requestedType
    : "all";

  const [skill] = parseSkills(q);
  const results: Result[] = [];
  let error = false;

  if (searching) {
    try {
      const supabase = await createClient();

      const searchBusinesses = async () => {
        if (type !== "all" && type !== "business") return;
        let request = supabase
          .from("businesses")
          .select("id,name,slug,description,location")
          .eq("is_public", true)
          .is("archived_at", null)
          .or(`name.ilike.%${q}%,description.ilike.%${q}%,location.ilike.%${q}%`)
          .order("name")
          .limit(12);
        if (location) request = request.ilike("location", place);
        const { data, error: queryError } = await request;
        if (queryError) error = true;
        for (const item of data ?? []) {
          results.push({
            id: item.id,
            type: "business",
            title: item.name,
            description: item.description,
            meta: item.location,
            href: "/empresas/" + item.slug,
            badge: "Empresa",
          });
        }
      };

      const searchListings = async () => {
        if (type !== "all" && type !== "listing") return;
        let request = supabase
          .from("listings")
          .select("id,title,description,type,location")
          .eq("status", "PUBLISHED")
          .or(`title.ilike.%${q}%,description.ilike.%${q}%,location.ilike.%${q}%${skill ? `,skills.cs.{"${skill}"}` : ""}`)
          .order("created_at", { ascending: false })
          .limit(12);
        if (location) request = request.ilike("location", place);
        const { data, error: queryError } = await request;
        if (queryError) error = true;
        for (const item of data ?? []) {
          results.push({
            id: item.id,
            type: "listing",
            title: item.title,
            description: item.description,
            meta: [item.type === "PRODUCT" ? "Produto" : "Serviço", item.location].filter(Boolean).join(" · "),
            href: "/marketplace/" + item.id,
            badge: item.type === "PRODUCT" ? "Produto" : "Serviço",
          });
        }
      };

      const searchOpportunities = async () => {
        if (type !== "all" && type !== "opportunity") return;
        let request = supabase
          .from("opportunities")
          .select("id,title,slug,description,type,organization,location")
          .eq("status", "PUBLISHED")
          .or(`title.ilike.%${q}%,description.ilike.%${q}%,organization.ilike.%${q}%,location.ilike.%${q}%${skill ? `,skills.cs.{"${skill}"}` : ""}`)
          .order("closes_at", { ascending: true, nullsFirst: false })
          .limit(12);
        if (location) request = request.ilike("location", place);
        const { data, error: queryError } = await request;
        if (queryError) error = true;
        for (const item of data ?? []) {
          results.push({
            id: item.id,
            type: "opportunity",
            title: item.title,
            description: item.description,
            meta: [item.organization, item.location].filter(Boolean).join(" · "),
            href: "/oportunidades/" + item.slug,
            badge: "Oportunidade",
          });
        }
      };

      const searchProfessionals = async () => {
        if (type !== "all" && type !== "professional") return;
        const { people, error: queryError } = await findPublicProfessionals(supabase, { query: q, location, limit: 12 });
        if (queryError) error = true;
        for (const person of people) {
          results.push({
            id: person.user_id,
            type: "professional",
            title: person.full_name,
            description: person.headline || person.about,
            meta: [person.business_name, person.location].filter(Boolean).join(" · "),
            href: "/profissionais/" + person.user_id,
            badge: "Profissional",
          });
        }
      };

      const searchContents = async () => {
        if (location || (type !== "all" && type !== "content")) return;
        const { data, error: queryError } = await supabase
          .from("repository_items")
          .select("id,title,slug,description")
          .eq("is_public", true)
          .or(`title.ilike.%${q}%,description.ilike.%${q}%`)
          .order("created_at", { ascending: false })
          .limit(12);
        if (queryError) error = true;
        for (const item of data ?? []) {
          results.push({ id: item.id, type: "content", title: item.title, description: item.description, meta: null, href: "/repositorio/" + item.slug, badge: "Conteúdo" });
        }
      };

      await Promise.all([searchBusinesses(), searchListings(), searchOpportunities(), searchProfessionals(), searchContents()]);
    } catch {
      error = true;
    }
  }

  const grouped = (["business", "listing", "opportunity", "professional", "content"] as const)
    .map((itemType) => ({
      type: itemType,
      label: resultLabel(itemType),
      items: results.filter((item) => item.type === itemType),
    }))
    .filter((group) => group.items.length);

  return (
    <main className="global-search-page">
      <div className="container">
        <section className="global-search-hero">
          <span className="eyebrow">Pesquisa transversal</span>
          <h1>Encontre o que procura em todo o MozEmpresas.</h1>
          <p>Uma única pesquisa para descobrir empresas, pessoas, produtos, serviços, oportunidades e conteúdos.</p>
          <TrackedSearchForm query={q} type={type} location={location} />
          <div className="global-search-hint"><span>Pesquisa transversal</span><small>Use uma palavra-chave ou necessidade. O sistema procura nas áreas públicas disponíveis.</small></div>
        </section>

        {!searching ? (
          <section className="global-search-empty">
            <span className="eyebrow">Comece a pesquisar</span>
            <h2>Pesquise por uma necessidade, empresa ou oferta.</h2>
            <p>Ex.: construção, contabilidade, transporte, tecnologia ou o nome de uma empresa.</p>
            <div className="global-search-shortcuts">
              <Link href="/pesquisa?q=construção">Construção</Link>
              <Link href="/pesquisa?q=contabilidade">Contabilidade</Link>
              <Link href="/pesquisa?q=tecnologia">Tecnologia</Link>
              <Link href="/pesquisa?q=logística">Logística</Link>
            </div>
          </section>
        ) : (
          <section className="global-search-results">
            <div className="global-search-results-head">
              <div>
                <span className="eyebrow">Resultados</span>
                <h2>{results.length} resultado{results.length === 1 ? "" : "s"}{q ? ` para “${q}”` : ""}{location ? ` em ${location}` : ""}</h2>
              </div>
              <Link href="/pesquisa" className="text-link">Nova pesquisa →</Link>
            </div>

            {error && <div className="notice">Alguns resultados não puderam ser carregados. Pode continuar a pesquisar noutras áreas.</div>}

            {grouped.length ? (
              <div className="global-search-groups">
                {grouped.map((group) => (
                  <section className="global-search-group" key={group.type}>
                    <div className="global-search-group-head">
                      <div><span className="eyebrow">{group.label}</span><strong>{group.items.length} resultado{group.items.length === 1 ? "" : "s"}</strong></div>
                      <Link href={areas[group.type].href}>Explorar todos →</Link>
                    </div>
                    <div className="global-search-list">
                      {group.items.map((item) => (
                        <Link href={item.href} className="global-search-result" key={item.type + item.id}>
                          <div className="global-search-result-icon">{areas[item.type].icon}</div>
                          <div className="global-search-result-body">
                            <div className="global-search-result-top"><span>{item.badge}</span>{item.meta && <small>{item.meta}</small>}</div>
                            <h3>{item.title}</h3>
                            <p>{item.description || "Consulte os detalhes para conhecer esta publicação."}</p>
                          </div>
                          <b className="global-search-result-arrow">→</b>
                        </Link>
                      ))}
                    </div>
                  </section>
                ))}
              </div>
            ) : (
              <div className="global-search-empty">
                <span className="eyebrow">Sem resultados</span>
                <h2>Não encontrámos correspondências.</h2>
                <p>Experimente outro termo ou pesquise em “Tudo” para ampliar a descoberta.</p>
                <div className="global-search-shortcuts">
                  <Link href="/empresas">Explorar empresas</Link>
                  <Link href="/marketplace">Explorar ofertas</Link>
                  <Link href="/oportunidades">Ver oportunidades</Link>
                  <Link href="/profissionais">Explorar profissionais</Link>
                </div>
              </div>
            )}
          </section>
        )}
      </div>
    </main>
  );
}
