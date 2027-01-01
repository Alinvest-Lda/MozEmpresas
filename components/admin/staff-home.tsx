import Link from "next/link";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformPermission } from "@/lib/auth/platform-permissions";

type Card = { permission: PlatformPermission; href: string; title: string; description: string; count?: (supabase: SupabaseClient) => PromiseLike<{ count: number | null; error: unknown }> };

const head = { count: "exact" as const, head: true };
const cards: Card[] = [
  { permission: "support.manage", href: "/dashboard/admin/suporte", title: "Atendimentos por concluir", description: "Pedidos de assistência abertos ou em curso.", count: (s) => s.from("support_tickets").select("id", head).in("status", ["OPEN", "IN_PROGRESS", "WAITING_USER"]) },
  { permission: "support.manage", href: "/dashboard/admin/contactos?estado=NEW", title: "Mensagens novas", description: "Contactos do formulário público sem tratamento.", count: (s) => s.from("contact_messages").select("id", head).eq("status", "NEW") },
  { permission: "trust.review", href: "/dashboard/admin/confianca", title: "Verificação e dossiers", description: "Pedidos de empresas à espera de análise ou preparação.", count: (s) => s.from("business_trust_requests").select("id", head).in("status", ["UNDER_REVIEW", "IN_PREPARATION", "IN_REVIEW"]) },
  { permission: "businesses.view", href: "/dashboard/admin/empresas", title: "Empresas", description: "Perfis activos no directório e privados.", count: (s) => s.from("businesses").select("id", head).is("archived_at", null) },
  { permission: "listings.view", href: "/dashboard/admin/ofertas?status=PUBLISHED", title: "Ofertas publicadas", description: "Produtos e serviços visíveis no marketplace.", count: (s) => s.from("listings").select("id", head).eq("status", "PUBLISHED") },
  { permission: "opportunities.view", href: "/dashboard/admin/oportunidades?estado=PUBLISHED", title: "Oportunidades publicadas", description: "Publicações abertas à participação.", count: (s) => s.from("opportunities").select("id", head).eq("status", "PUBLISHED") },
  { permission: "content.manage", href: "/dashboard/admin/repositorio", title: "Recursos do repositório", description: "Guias, modelos e documentos da equipa.", count: (s) => s.from("repository_items").select("id", head) },
  { permission: "content.manage", href: "/dashboard/admin/avaliacoes", title: "Avaliações de empresas", description: "Comentários de compradores para moderação.", count: (s) => s.from("reviews").select("id", head) },
  { permission: "commercial.manage", href: "/dashboard/admin/catalogo", title: "Catálogo e preços", description: "Serviços, créditos, publicidade e planos." },
  { permission: "businesses.manage", href: "/dashboard/admin/categorias", title: "Categorias", description: "Actividades usadas no directório e nas ofertas." },
  { permission: "partners.view", href: "/dashboard/admin/parceiros/gestao", title: "Gestão institucional", description: "Parceiros, contratos, campanhas e relatórios." },
  { permission: "partners.manage", href: "/dashboard/admin/parceiros/controlo", title: "Controlo e continuidade", description: "Prazos, renovações e acções com parceiros." },
  { permission: "commercial.manage", href: "/dashboard/admin/parceiros/reconciliacao", title: "Conciliação de parceiros", description: "Verificação dos registos financeiros de parceiros." },
];

export async function StaffHome({ supabase, permissions }: { supabase: SupabaseClient; permissions: readonly PlatformPermission[] }) {
  const visible = cards.filter((card) => permissions.includes(card.permission));
  const counts = await Promise.all(visible.map(async (card) => {
    if (!card.count) return null;
    const { count, error } = await card.count(supabase);
    return error || count === null ? "—" : count.toLocaleString("pt-MZ");
  }));
  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div className="dashboard-welcome"><span className="dashboard-kicker">Operação interna</span><h1>O seu trabalho</h1><p>As áreas abaixo correspondem às permissões do seu cargo.</p></div></header>
    <nav className="metric-cards wide" aria-label="Áreas disponíveis">{visible.map((card, index) => <Link href={card.href} key={card.href}><span>{card.title}</span>{counts[index] === null ? null : <strong>{counts[index]}</strong>}<small>{card.description}</small><b>Abrir <span aria-hidden="true">→</span></b></Link>)}</nav>
    {visible.length ? null : <p className="notice">O seu cargo ainda não tem áreas atribuídas. Contacte o Super Admin.</p>}
  </div></main>;
}
