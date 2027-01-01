export const dynamic = "force-dynamic";

import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { PLATFORM_ROLE_PERMISSIONS } from "@/lib/auth/platform-permissions";
import { markNotificationRead, markAllNotificationsRead } from "@/lib/notifications/actions";
import styles from "./notificacoes.module.css";

function dateLabel(value: string) {
  const date = new Date(value);
  return Number.isNaN(date.getTime())
    ? "Data indisponível"
    : new Intl.DateTimeFormat("pt-MZ", { dateStyle: "medium", timeStyle: "short", timeZone: "Africa/Maputo" }).format(date);
}

const typeLabels: Record<string, string> = {
  SERVICE_REQUEST: "Serviços",
  SUPPORT: "Suporte",
  ORDER: "Comprar e vender",
  OPPORTUNITY_APPLICATION: "Oportunidades",
  OPPORTUNITY_APPLICATION_STATUS: "Candidaturas",
  CONTACT_MESSAGE: "Mensagens de contacto",
  BUSINESS_REVIEW: "Avaliações",
  SUPPORT_REPLY: "Suporte",
  PAYMENT: "Pagamentos",
  ADVERTISING: "Publicidade",
  ACCOUNT: "Conta",
  SYSTEM: "Sistema",
  SAVED_SEARCH_MATCH: "Pesquisa guardada",
  PARTNER_OPERATIONS: "Operações institucionais",
  BUSINESS_TRUST: "Verificação e dossiers",
  COMMERCIAL_DEADLINE: "Prazos e renovações",
  BUSINESS_RECOMMENDATION: "Cartas de recomendação",
  PROFESSIONAL_CONNECTION_REQUEST: "Rede profissional",
  PROFESSIONAL_CONNECTION_ACCEPTED: "Rede profissional",
};

type Notification = {
  id: string;
  type: string;
  title: string;
  body: string | null;
  resource_type: string | null;
  resource_id: string | null;
  read_at: string | null;
  created_at: string;
};

export default async function NotificationsPage({ searchParams }: { searchParams?: Promise<{ filter?: string }> }) {
  const params = await searchParams;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return null;

  const [{ data: notifications }, { data: platformMember }] = await Promise.all([
    supabase.from("notifications")
      .select("id,type,title,body,resource_type,resource_id,read_at,created_at")
      .eq("user_id", user.id)
      .order("created_at", { ascending: false })
      .limit(100),
    supabase.from("platform_members").select("role,active").eq("user_id", user.id).maybeSingle(),
  ]);

  const rawNotifications = (notifications ?? []) as Notification[];
  const availableFilters = new Set(["all", "unread", "read", ...rawNotifications.map((item) => item.type)]);
  const filter = availableFilters.has(params?.filter || "all") ? params?.filter || "all" : "all";
  const businessIds = [...new Set(rawNotifications.filter((n) => n.resource_type === "BUSINESS" && n.resource_id).map((n) => n.resource_id as string))];
  const listingIds = [...new Set(rawNotifications.filter((n) => n.resource_type === "LISTING" && n.resource_id).map((n) => n.resource_id as string))];
  const opportunityIds = [...new Set(rawNotifications.filter((n) => n.resource_type === "OPPORTUNITY" && n.resource_id).map((n) => n.resource_id as string))];
  const [businessRows, listingRows, opportunityRows] = await Promise.all([
    businessIds.length ? supabase.from("businesses").select("id,slug").in("id", businessIds) : Promise.resolve({ data: [] }),
    listingIds.length ? supabase.from("listings").select("id").in("id", listingIds) : Promise.resolve({ data: [] }),
    opportunityIds.length ? supabase.from("opportunities").select("id,slug").in("id", opportunityIds) : Promise.resolve({ data: [] }),
  ]);

  const resourceLinks = new Map<string, string>();
  (businessRows.data ?? []).forEach((item: { id: string; slug: string }) => resourceLinks.set("BUSINESS:" + item.id, "/empresas/" + item.slug));
  (listingRows.data ?? []).forEach((item: { id: string }) => resourceLinks.set("LISTING:" + item.id, "/marketplace/" + item.id));
  (opportunityRows.data ?? []).forEach((item: { id: string; slug: string }) => resourceLinks.set("OPPORTUNITY:" + item.id, "/oportunidades/" + item.slug));
  for (const item of rawNotifications) {
    if (item.resource_type === "OPPORTUNITY_RECEIVED_APPLICATION" && item.resource_id) resourceLinks.set("OPPORTUNITY_RECEIVED_APPLICATION:" + item.resource_id, "/dashboard/oportunidades/" + item.resource_id + "/candidaturas");
    if (item.resource_type === "OPPORTUNITY_APPLICATION" && item.resource_id) resourceLinks.set("OPPORTUNITY_APPLICATION:" + item.resource_id, "/dashboard/candidaturas");
    if (item.resource_type === "BUSINESS_TRUST_REQUEST" && item.resource_id) resourceLinks.set("BUSINESS_TRUST_REQUEST:" + item.resource_id, "/dashboard/confianca/" + item.resource_id);
    if (item.resource_type === "BUSINESS_TRUST_REVIEW" && item.resource_id) resourceLinks.set("BUSINESS_TRUST_REVIEW:" + item.resource_id, "/dashboard/admin/confianca/" + item.resource_id);
    if (item.resource_type === "BUSINESS_RECOMMENDATION" && item.resource_id) resourceLinks.set("BUSINESS_RECOMMENDATION:" + item.resource_id, "/dashboard/confianca/recomendacoes?empresa=" + item.resource_id);
    if (item.type === "COMMERCIAL_DEADLINE" && item.resource_id) {
      const target = item.resource_type === "SERVICE_SUBSCRIPTION" ? "/dashboard/servicos#renovacoes"
        : item.resource_type === "BUSINESS_PROMOTION" ? "/dashboard/publicidade?repetir=" + item.resource_id + "#contratar"
        : "/dashboard/confianca";
      resourceLinks.set(item.resource_type + ":" + item.resource_id, target);
    }
    if (item.resource_type === "CONTACT_MESSAGE" && item.resource_id) resourceLinks.set("CONTACT_MESSAGE:" + item.resource_id, "/dashboard/admin/contactos?mensagem=" + item.resource_id);
  }

  const items = rawNotifications.filter((item) =>
    filter === "unread" ? !item.read_at
      : filter === "read" ? Boolean(item.read_at)
      : filter === "all" || item.type === filter
  );
  const unread = rawNotifications.filter((item) => !item.read_at).length;
  const types = [...new Set(rawNotifications.map((item) => item.type).filter(Boolean))];
  const isSuperAdmin = Boolean(platformMember?.active && platformMember.role === "super_admin");
  const handlesSupport = Boolean(platformMember?.active && (PLATFORM_ROLE_PERMISSIONS[platformMember.role] ?? []).includes("support.manage"));
  const heading = filter === "unread" ? "Por ler"
    : filter === "read" ? "Lidas"
    : filter !== "all" ? (typeLabels[filter] || filter)
    : "Todas as notificações";

  return (
    <main className={`dashboard-main ${styles.page}`}>
      <div className={`dashboard-content ${styles.content}`}>
        <header className="dashboard-topbar">
          <div className="dashboard-welcome">
            <span className="dashboard-kicker">{isSuperAdmin ? "Administração global · Actividade" : "Conta · Centro de actividade"}</span>
            <h1>Notificações</h1>
            <p>Consulte alertas, acompanhe actualizações e abra directamente o registo relacionado quando existir uma acção a tratar.</p>
          </div>
          <div className="page-summary">
            <strong>{unread.toLocaleString("pt-MZ")} por ler</strong>
            <small>{rawNotifications.length.toLocaleString("pt-MZ")} notificações recentes</small>
          </div>
        </header>

        {unread > 0 ? (
          <div className={styles.toolbar}>
            <p>As notificações por ler ficam destacadas até serem marcadas como lidas.</p>
            <form action={markAllNotificationsRead}>
              <button className="btn secondary" type="submit">Marcar todas como lidas</button>
            </form>
          </div>
        ) : null}

        <section className={styles.panel} aria-labelledby="notifications-heading">
          <div className={styles.panelHeader}>
            <div>
              <span className={styles.kicker}>{unread > 0 ? `${unread} por ler` : "Tudo em dia"}</span>
              <h2 id="notifications-heading">{heading}</h2>
              <p>O histórico apresenta até 100 notificações recentes.</p>
            </div>
          </div>

          <nav className="commerce-nav notification-tabs" aria-label="Filtros de notificações">
            <Link href="/dashboard/notificacoes?filter=all" aria-current={filter === "all" ? "page" : undefined}>Todas</Link>
            <Link href="/dashboard/notificacoes?filter=unread" aria-current={filter === "unread" ? "page" : undefined}>Por ler ({unread})</Link>
            <Link href="/dashboard/notificacoes?filter=read" aria-current={filter === "read" ? "page" : undefined}>Lidas</Link>
            {types.map((type) => (
              <Link key={type} href={"/dashboard/notificacoes?filter=" + encodeURIComponent(type)} aria-current={filter === type ? "page" : undefined}>
                {typeLabels[type] || type}
              </Link>
            ))}
          </nav>

          {items.length ? (
            <div className={styles.list}>
              {items.map((item) => {
                const resourceKey = item.resource_type && item.resource_id
                  ? String(item.resource_type).toUpperCase() + ":" + item.resource_id
                  : "";
                const resourceLink = resourceLinks.get(resourceKey) ?? (isSuperAdmin && item.resource_type === "PARTNER_SERVICE_ENGAGEMENT" ? "/dashboard/admin/parceiros/gestao#execucoes" : isSuperAdmin && item.resource_type === "PARTNER_AD_CAMPAIGN" ? "/dashboard/admin/parceiros/gestao#campanhas" : undefined);
                return (
                  <article key={item.id} className={`${styles.notification} ${item.read_at ? "" : styles.unread}`}>
                    <div className={styles.notificationBody}>
                      <div className={styles.itemMeta}>
                        <span className={styles.typePill}>{typeLabels[item.type] || item.type}</span>
                        {!item.read_at ? <span className={styles.unreadMark}>Por ler</span> : null}
                      </div>
                      <h3>{item.title}</h3>
                      {item.body ? <p>{item.body}</p> : null}
                      <time dateTime={item.created_at}>{dateLabel(item.created_at)}</time>
                    </div>
                    <div className={styles.actions}>
                      {!item.read_at ? (
                        <form action={markNotificationRead}>
                          <input type="hidden" name="notificationId" value={item.id} />
                          <button className={styles.textAction} type="submit">Marcar como lida</button>
                        </form>
                      ) : null}
                      {item.resource_type === "SERVICE_REQUEST" ? <Link className={styles.textAction} href="/dashboard/servicos">Abrir serviço <span aria-hidden="true">→</span></Link> : null}
                      {item.resource_type === "SUPPORT_TICKET" ? <Link className={styles.textAction} href={handlesSupport ? "/dashboard/admin/suporte" : "/dashboard/suporte#atendimentos"}>Abrir atendimento <span aria-hidden="true">→</span></Link> : null}
                      {item.resource_type === "ORDER" ? <Link className={styles.textAction} href="/dashboard/marketplace?tab=negociacoes">Abrir negociação <span aria-hidden="true">→</span></Link> : null}
                      {item.type === "PROFESSIONAL_CONNECTION_REQUEST" ? <Link className={styles.textAction} href="/dashboard/rede?tab=incoming">Ver pedido <span aria-hidden="true">→</span></Link> : null}
                      {item.type === "PROFESSIONAL_CONNECTION_ACCEPTED" ? <Link className={styles.textAction} href="/dashboard/rede?tab=network">Ver contacto <span aria-hidden="true">→</span></Link> : null}
                      {resourceLink ? <Link className={styles.textAction} href={resourceLink}>Abrir registo <span aria-hidden="true">→</span></Link> : null}
                    </div>
                  </article>
                );
              })}
            </div>
          ) : (
            <div className={styles.emptyState}>
              <span aria-hidden="true">✓</span>
              <strong>Não existem notificações neste filtro.</strong>
              <p>Quando houver uma actualização relevante, ela aparecerá aqui.</p>
            </div>
          )}
        </section>
      </div>
    </main>
  );
}
