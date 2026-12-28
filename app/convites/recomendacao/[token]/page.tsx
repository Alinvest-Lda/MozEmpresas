export const dynamic = "force-dynamic";
export const metadata = { robots: { index: false, follow: false } };

import { redirect, notFound } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { acceptBusinessRecommendationInvitation } from "@/lib/businesses/recommendation-actions";

export default async function AcceptRecommendationInvitation({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  if (!/^[0-9a-f]{64}$/i.test(token)) notFound();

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
    <main className="dashboard-main">
      <div className="dashboard-content" style={{maxWidth:720}}>
        <section className="business-manage-card">
          <span className="dashboard-kicker">Convite empresarial</span>
          <h1>Responder a um pedido de recomendação</h1>
          <p>Seleccione a empresa que representa. A aceitação confirma que a organização recebeu o pedido; a relação comercial e o texto final continuam sujeitos à validação explícita da empresa recomendante.</p>
          {businesses.length ? (
            <form action={acceptBusinessRecommendationInvitation} className="responsive-form-card">
              <input type="hidden" name="token" value={token} />
              <label htmlFor="recommenderBusinessId">Empresa que irá responder</label>
              <select id="recommenderBusinessId" name="recommenderBusinessId" required defaultValue="">
                <option value="" disabled>Seleccione a empresa</option>
                {businesses.map((business) => <option key={business.id} value={business.id}>{business.name}</option>)}
              </select>
              <button className="btn primary" type="submit">Aceitar convite e continuar</button>
            </form>
          ) : (
            <p className="notice">A sua conta ainda não tem uma empresa que possa representar. Registe ou associe primeiro a empresa ao seu utilizador e volte a abrir este convite.</p>
          )}
        </section>
      </div>
    </main>
  );
}
