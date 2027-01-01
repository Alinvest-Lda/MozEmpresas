export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { signOut } from "@/lib/auth/actions";
import { secondFactorState } from "@/lib/auth/second-factor";
import { safeInternalRedirect } from "@/lib/security/redirect";
import { SecondFactorChallengeForm } from "@/components/second-factor-forms";

export const metadata = { title: "Verificação em dois passos", robots: { index: false } };

export default async function SecondFactorPage({ searchParams }: { searchParams: Promise<{ next?: string }> }) {
  const next = safeInternalRedirect((await searchParams).next);
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  if (await secondFactorState(supabase, user) !== "PENDING") redirect(next ?? "/dashboard");

  return <main className="auth-page"><div className="auth-shell">
    <aside className="auth-brand-panel">
      <Link href="/" className="auth-logo">Moz<span>Empresas</span></Link>
      <h1>Confirme que é mesmo você.</h1>
      <p>Esta conta tem a verificação em dois passos activa. Além da password, pedimos o código da aplicação instalada no seu telemóvel.</p>
    </aside>
    <section className="auth-card">
      <span className="eyebrow">Segundo passo</span>
      <h2>Código de verificação</h2>
      <p className="muted">Abra a aplicação de códigos e escreva o código da conta MozEmpresas.</p>
      <SecondFactorChallengeForm next={next ?? undefined} />
      <p className="muted">Perdeu o telemóvel? Peça à administração para retirar a verificação através dos <Link href="/contactos">contactos</Link>.</p>
      <form action={signOut}><button className="btn" type="submit">Sair e usar outra conta</button></form>
    </section>
  </div></main>;
}
