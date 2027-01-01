export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { verifiedFactor } from "@/lib/auth/second-factor";
import { SecondFactorDisableForm, SecondFactorSetup } from "@/components/second-factor-forms";

export default async function SecondFactorSetupPage({ searchParams }: { searchParams: Promise<{ equipa?: string; activada?: string; desactivada?: string }> }) {
  const params = await searchParams;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const { data: member } = await supabase.from("platform_members").select("active").eq("user_id", user.id).maybeSingle();
  const staff = member?.active === true;
  const active = Boolean(verifiedFactor(user));

  return <main className="dashboard-main"><div className="dashboard-content">
    <header className="dashboard-topbar">
      <div><span className="dashboard-kicker">Conta · Segurança</span><h1>Verificação em dois passos</h1><p>Além da password, a entrada passa a pedir um código do seu telemóvel. Quem souber só a password não consegue entrar.</p></div>
      <Link className="btn" href="/dashboard/conta">Voltar à conta</Link>
    </header>
    {params.activada === "1" && active ? <p className="notice" role="status">Verificação em dois passos activada.</p> : null}
    {params.desactivada === "1" && !active ? <p className="notice" role="status">Verificação em dois passos desactivada.</p> : null}
    {staff && !active ? <p className="notice" role="status">As contas da equipa MozEmpresas precisam da verificação em dois passos para abrir a área interna.</p> : null}
    <section className="dashboard-section">
      <div className="dashboard-section-head"><div><span className="dashboard-kicker">Estado</span><h2>{active ? "Activa" : "Por activar"}</h2>
        <p>{active ? "A entrada nesta conta pede sempre o código." : "A activação demora cerca de um minuto e precisa do seu telemóvel."}</p></div>
        {active && staff ? <Link className="btn primary" href="/dashboard/admin">Abrir área interna</Link> : null}
      </div>
      {!active ? <SecondFactorSetup /> : staff ? <p className="muted">As contas da equipa não podem desactivar esta protecção. Se trocar de telemóvel, peça a um Super Admin para a retirar e active-a de novo.</p> : <SecondFactorDisableForm />}
    </section>
  </div></main>;
}
