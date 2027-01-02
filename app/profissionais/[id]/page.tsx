import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { cache } from "react";
import styles from "@/components/professionals.module.css";
import { TrackPageView } from "@/components/platform-tracking";
import { FavoriteButton } from "@/components/save-to-mozempresas";
import { findPublicProfessionals } from "@/lib/network/public-professionals";
import { cleanSearchText } from "@/lib/search/text";
import { createClient } from "@/lib/supabase/server";

const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const loadPerson = cache(async (id: string) => {
  if (!UUID.test(id)) return null;
  const { people } = await findPublicProfessionals(await createClient(), { userId: id, limit: 1 });
  return people[0] ?? null;
});

export async function generateMetadata({ params }: { params: Promise<{ id: string }> }): Promise<Metadata> {
  const person = await loadPerson((await params).id).catch(() => null);
  if (!person) return { title: "Profissional | MozEmpresas", robots: { index: false } };
  return { title: `${person.full_name} | MozEmpresas`, description: [person.headline, person.business_name, person.location].filter(Boolean).join(" · ").slice(0, 160) || "Perfil profissional no MozEmpresas." };
}

export default async function ProfessionalPage({ params }: { params: Promise<{ id: string }> }) {
  const person = await loadPerson((await params).id);
  if (!person) notFound();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  const terms = person.skills.map(cleanSearchText).filter((term) => term.length > 2).slice(0, 5);
  const now = new Date().toISOString();
  const { data: opportunities } = terms.length
    ? await supabase.from("opportunities").select("id,title,slug,organization,location").eq("status", "PUBLISHED")
      .or(terms.flatMap((term) => [`title.ilike.%${term}%`, `description.ilike.%${term}%`, `requirements.ilike.%${term}%`]).concat(`skills.ov.{${terms.map((term) => `"${term}"`).join(",")}}`).join(","))
      .or(`closes_at.is.null,closes_at.gt.${now}`).order("created_at", { ascending: false }).limit(4)
    : { data: [] };
  const { data: company } = person.business_slug
    ? await supabase.from("businesses").select("id").eq("slug", person.business_slug).maybeSingle() : { data: null };
  const { data: offers } = company
    ? await supabase.from("listings").select("id,title,type,location,skills").eq("business_id", company.id).eq("status", "PUBLISHED").order("created_at", { ascending: false }).limit(20)
    : { data: [] };
  const personSkills = new Set(person.skills.map((skill) => skill.toLowerCase()));
  const shared = (skills: string[] | null) => (skills ?? []).filter((skill) => personSkills.has(skill.toLowerCase())).length;
  const companyOffers = [...(offers ?? [])].sort((a, b) => shared(b.skills) - shared(a.skills)).slice(0, 4);
  const connectHref = "/dashboard/rede?q=" + encodeURIComponent(person.full_name);
  const own = user?.id === person.user_id;

  return <main className="page"><TrackPageView entityType="professional" entityId={person.user_id} source="professional_profile" /><div className="container">
    <Link href="/profissionais" className="muted">← Voltar aos profissionais</Link>
    <div className={styles.profile}>
      <div>
        <section className={styles.panel}>
          <div className={styles.head}><span className={styles.avatar} aria-hidden="true">{person.full_name.trim().slice(0, 1).toUpperCase()}</span>
            <div><h1>{person.full_name}</h1><p>{[person.headline, person.location].filter(Boolean).join(" · ") || "Moçambique"}</p></div></div>
          {person.about ? <p className={styles.text}>{person.about}</p> : null}
        </section>
        {person.skills.length ? <section className={styles.panel}><h2>Competências</h2><div className={styles.skills}>{person.skills.map((skill) => <Link key={skill} href={"/pesquisa?q=" + encodeURIComponent(skill)}>{skill}</Link>)}</div></section> : null}
        {person.experience_summary ? <section className={styles.panel}><h2>Experiência</h2><p className={styles.text}>{person.experience_summary}</p></section> : null}
      </div>
      <aside className={styles.aside}>
        <section className={styles.panel}><h2>{own ? "O seu perfil público" : "Ligar-se na rede"}</h2>
          <p className="muted">{own ? "É assim que os visitantes o vêem. Pode mudar os dados e a visibilidade quando quiser." : "Os contactos pessoais não são públicos. Envie um pedido de ligação com o motivo."}</p>
          <Link className="btn primary full" href={own ? "/dashboard/rede#perfil" : user ? connectHref : "/login?next=" + encodeURIComponent(connectHref)}>{own ? "Gerir o meu perfil" : user ? "Pedir ligação" : "Entrar para pedir ligação"}</Link>
          {own ? null : <FavoriteButton entityType="professional" entityId={person.user_id} title={person.full_name} href={"/profissionais/" + person.user_id} />}</section>
        {person.business_slug ? <section className={styles.panel}><h2>Empresa</h2><p>{person.business_name}</p><Link className="btn full" href={"/empresas/" + person.business_slug}>Ver a empresa</Link></section> : null}
        {companyOffers.length ? <section className={styles.panel}><h2>Ofertas da empresa</h2><div className={styles.links}>{companyOffers.map((offer) => <Link href={"/marketplace/" + offer.id} key={offer.id}><strong>{offer.title}</strong><small>{[offer.type === "PRODUCT" ? "Produto" : "Serviço", offer.location].filter(Boolean).join(" · ")}</small></Link>)}</div></section> : null}
        {opportunities?.length ? <section className={styles.panel}><h2>Oportunidades relacionadas</h2><div className={styles.links}>{opportunities.map((item) => <Link href={"/oportunidades/" + item.slug} key={item.id}><strong>{item.title}</strong><small>{[item.organization, item.location].filter(Boolean).join(" · ")}</small></Link>)}</div></section> : null}
      </aside>
    </div>
  </div></main>;
}
