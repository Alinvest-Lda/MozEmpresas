export const dynamic = "force-dynamic";
export const metadata = { robots: { index: false, follow: false } };

import { redirect, notFound } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { RecommendationForm } from "@/components/recommendation-form";
import styles from "@/components/operations.module.css";
import { acceptRecommendationInvitation } from "@/lib/businesses/recommendation-actions";

export default async function AcceptRecommendationInvitation({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  if (!/^[0-9a-f]{64}$/.test(token)) notFound();

  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login?next=" + encodeURIComponent("/convites/recomendacao/" + token));

  const [{ data: owned }, { data: memberships }] = await Promise.all([
    supabase.from("businesses").select("id,name").eq("owner_id", user.id).is("archived_at", null),
    supabase.from("business_members").select("business_id").eq("user_id", user.id).in("role", ["owner", "admin"]),
  ]);
  const memberIds = [...new Set((memberships ?? []).map((item) => item.business_id))];
  const { data: memberBusinesses } = memberIds.length
    ? await supabase.from("businesses").select("id,name").in("id", memberIds).is("archived_at", null)
    : { data: [] as { id: string; name: string }[] };
  const businesses = [...(owned ?? []), ...(memberBusinesses ?? []).filter((item) => !(owned ?? []).some((own) => own.id === item.id))];

  return (
    <main className="page">
      <div className="container" style={{maxWidth:720}}>
        <section className={styles.panel}>
          <span className="dashboard-kicker">Convite empresarial</span>
          <h1 style={{margin:0}}>Responder a um pedido de recomendação</h1>
          <p>Seleccione a empresa que representa. Aceitar o convite não aprova a carta: a seguir pode alterar o texto, enviar um PDF ou recusar.</p>
          {businesses.length ? (
            <RecommendationForm action={acceptRecommendationInvitation} submitLabel="Aceitar convite" primary>
              <input type="hidden" name="token" value={token} />
              <label className={styles.wide}>Empresa que vai responder<select name="recommenderBusinessId" required>{businesses.map((business) => <option key={business.id} value={business.id}>{business.name}</option>)}</select></label>
            </RecommendationForm>
          ) : (
            <p className="notice">A sua conta ainda não tem uma empresa que possa representar. Registe ou associe primeiro a empresa ao seu utilizador e volte a abrir este convite.</p>
          )}
        </section>
      </div>
    </main>
  );
}
