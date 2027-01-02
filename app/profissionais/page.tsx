import type { Metadata } from "next";
import Link from "next/link";
import { ProfessionalCard } from "@/components/professional-card";
import styles from "@/components/professionals.module.css";
import { findPublicProfessionals, type PublicProfessional } from "@/lib/network/public-professionals";
import { createClient } from "@/lib/supabase/server";

export const metadata: Metadata = {
  title: "Profissionais | MozEmpresas",
  description: "Encontre profissionais em Moçambique por função, competência, empresa ou localização.",
};

export default async function ProfessionalsPage({ searchParams }: { searchParams: Promise<{ q?: string; local?: string }> }) {
  const params = await searchParams;
  const query = (params.q || "").trim().slice(0, 100), location = (params.local || "").trim().slice(0, 100);
  let people: PublicProfessional[] = [], failed = false, signedIn = false;
  try {
    const supabase = await createClient();
    const [result, { data }] = await Promise.all([findPublicProfessionals(supabase, { query, location, limit: 48 }), supabase.auth.getUser()]);
    people = result.people; failed = result.error; signedIn = Boolean(data.user);
  } catch { failed = true; }

  return <main className="page"><div className="container">
    <div className="page-header"><span className="eyebrow">Rede profissional</span><h1>Profissionais</h1>
      <p className="muted">Encontre pessoas por função, competência, empresa ou localização. Aparece aqui quem escolheu ter o perfil público.</p></div>
    <form action="/profissionais" className={styles.search} role="search">
      <input name="q" defaultValue={query} maxLength={100} placeholder="Ex.: contabilidade, procurement, Beira" aria-label="Pesquisar profissionais" />
      <input name="local" defaultValue={location} maxLength={100} placeholder="Cidade ou província" aria-label="Localização" />
      <button className="btn primary" type="submit">Pesquisar</button>
    </form>
    {failed ? <p className="notice" role="alert">Não foi possível carregar os profissionais. Tente novamente dentro de momentos.</p>
      : people.length ? <><div className="result-bar"><span>{people.length === 48 ? "Os 48 perfis mais recentes" : people.length === 1 ? "1 perfil" : people.length + " perfis"}{query ? ` para “${query}”` : ""}{location ? ` em ${location}` : ""}</span></div>
        <div className={styles.grid}>{people.map((person) => <ProfessionalCard person={person} key={person.user_id} />)}</div></>
      : <div className="empty card"><h2>{query || location ? "Nenhum perfil público corresponde à pesquisa." : "Ainda não existem perfis públicos."}</h2>
        <p>{signedIn ? "Na sua rede encontra também quem só se mostra a utilizadores com conta." : "Com uma conta encontra também quem só se mostra a utilizadores registados."}</p>
        <Link className="btn" href={signedIn ? "/dashboard/rede" + (query ? "?q=" + encodeURIComponent(query) : "") : "/pesquisa" + (query ? "?q=" + encodeURIComponent(query) : "")}>{signedIn ? "Procurar na rede" : "Pesquisar em tudo"}</Link></div>}
    <section className={styles.invite}><div><strong>Quer ser encontrado?</strong><p>Crie o seu perfil profissional e decida quem o vê: toda a gente, só utilizadores com conta, só os seus contactos ou ninguém.</p></div>
      <Link className="btn primary" href={signedIn ? "/dashboard/rede#perfil" : "/registo"}>{signedIn ? "Gerir o meu perfil" : "Criar conta"}</Link></section>
  </div></main>;
}
