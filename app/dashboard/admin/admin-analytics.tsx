import { getSuperAdminContext } from "@/lib/auth/super-admin";
import styles from "./admin-analytics.module.css";
import { createAdminClient } from "@/lib/security/rate-limit";

const DAY_MS = 24 * 60 * 60 * 1000;
const MAPUTO_TIME_ZONE = "Africa/Maputo";
const maputoDateParts = new Intl.DateTimeFormat("en-GB", {
  timeZone: MAPUTO_TIME_ZONE,
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
});

const dateKey = (date: Date) => {
  const parts = Object.fromEntries(
    maputoDateParts.formatToParts(date).map(({ type, value }) => [type, value]),
  );
  return `${parts.year}-${parts.month}-${parts.day}`;
};

function formatNumber(value: number) {
  return new Intl.NumberFormat("pt-MZ").format(value);
}

export default async function AdminAnalytics() {
  const { supabase, authorized } = await getSuperAdminContext();
  if (!authorized) return null;

  const now = new Date();
  const todayParts = Object.fromEntries(
    maputoDateParts.formatToParts(now).map(({ type, value }) => [type, value]),
  );
  const today = new Date(Date.UTC(
    Number(todayParts.year),
    Number(todayParts.month) - 1,
    Number(todayParts.day),
  ));
  // Maputo is UTC+02:00: include the full first calendar day in the 14-day window.
  const since = new Date(today.getTime() - 13 * DAY_MS - 2 * 60 * 60 * 1000);
  const sinceIso = since.toISOString();
  const [ 
    businessesResult,
    usersResult,
    listingsResult,
    requestsResult,
    businessActivityResult,
    userActivityResult,
    listingActivityResult,
    requestActivityResult,
  ] = await Promise.all([
    supabase.from("businesses").select("id", { count: "exact", head: true }),
    supabase.from("profiles").select("id", { count: "exact", head: true }),
    supabase.from("listings").select("id", { count: "exact", head: true }),
    supabase.from("service_requests").select("id", { count: "exact", head: true }),
    supabase.from("businesses").select("created_at").gte("created_at", sinceIso).order("created_at", { ascending: true }).limit(1500),
    supabase.from("profiles").select("created_at").gte("created_at", sinceIso).order("created_at", { ascending: true }).limit(1500),
    supabase.from("listings").select("created_at").gte("created_at", sinceIso).order("created_at", { ascending: true }).limit(1500),
    supabase.from("service_requests").select("created_at").gte("created_at", sinceIso).order("created_at", { ascending: true }).limit(1500),
  ]);
  const totalBusinesses = businessesResult.error ? null : businessesResult.count;
  const totalUsers = usersResult.error ? null : usersResult.count;
  const totalListings = listingsResult.error ? null : listingsResult.count;
  const totalRequests = requestsResult.error ? null : requestsResult.count;
  const businessActivity = businessActivityResult.error ? null : businessActivityResult.data;
  const userActivity = userActivityResult.error ? null : userActivityResult.data;
  const listingActivity = listingActivityResult.error ? null : listingActivityResult.data;
  const requestActivity = requestActivityResult.error ? null : requestActivityResult.data;
  const activityError = [businessActivityResult, userActivityResult, listingActivityResult, requestActivityResult].some((query) => Boolean(query.error));

  const since30Days = new Date(now.getTime() - 30 * DAY_MS).toISOString();
  // This dashboard is already gated by getSuperAdminContext. Use a server-only
  // service client for aggregate counts because several source tables intentionally
  // do not expose raw rows to authenticated users through RLS.
  const metricsClient = createAdminClient();
  let profileViews: number | null = null;
  let contactClicks: number | null = null;
  let searchSubmissions: number | null = null;
  let opportunityApplications: number | null = null;
  let adImpressions: number | null = null;
  let adClicks: number | null = null;
  if (metricsClient) {
    const [
      profileViewsResult,
      contactClicksResult,
      searchSubmissionsResult,
      opportunityApplicationsResult,
      adImpressionsResult,
      adClicksResult,
    ] = await Promise.all([
      metricsClient.from("platform_conversion_events").select("id", { count: "exact", head: true }).eq("event_type", "PROFILE_VIEW").gte("created_at", since30Days),
      metricsClient.from("platform_conversion_events").select("id", { count: "exact", head: true }).eq("event_type", "CONTACT_CLICK").gte("created_at", since30Days),
      metricsClient.from("platform_conversion_events").select("id", { count: "exact", head: true }).eq("event_type", "SEARCH_SUBMITTED").gte("created_at", since30Days),
      metricsClient.from("opportunity_applications").select("id", { count: "exact", head: true }).gte("submitted_at", since30Days),
      metricsClient.from("ad_delivery_events").select("id", { count: "exact", head: true }).eq("event_type", "IMPRESSION").gte("created_at", since30Days),
      metricsClient.from("ad_delivery_events").select("id", { count: "exact", head: true }).eq("event_type", "CLICK").gte("created_at", since30Days),
    ]);
    profileViews = profileViewsResult.error ? null : profileViewsResult.count;
    contactClicks = contactClicksResult.error ? null : contactClicksResult.count;
    searchSubmissions = searchSubmissionsResult.error ? null : searchSubmissionsResult.count;
    opportunityApplications = opportunityApplicationsResult.error ? null : opportunityApplicationsResult.count;
    adImpressions = adImpressionsResult.error ? null : adImpressionsResult.count;
    adClicks = adClicksResult.error ? null : adClicksResult.count;
  }
  const performanceMetrics = [
    { label: "Visualizações de perfis", value: profileViews, hint: "eventos registados" },
    { label: "Cliques de contacto", value: contactClicks, hint: "telefone, email ou website" },
    { label: "Pesquisas submetidas", value: searchSubmissions, hint: "recolha iniciada nesta versão" },
    { label: "Candidaturas", value: opportunityApplications, hint: "participações submetidas" },
    { label: "Impressões publicitárias", value: adImpressions, hint: "entregas registadas" },
    { label: "Cliques publicitários", value: adClicks, hint: adImpressions && adImpressions > 0 && adClicks !== null ? `CTR ${((adClicks / adImpressions) * 100).toLocaleString("pt-MZ", { maximumFractionDigits: 1 })}%` : "CTR indisponível sem impressões" },
  ] as const;

  const days = Array.from({ length: 14 }, (_, index) => {
    const day = new Date(today.getTime() - (13 - index) * DAY_MS);
    return {
      key: dateKey(day),
      label: day.toLocaleDateString("pt-MZ", {
        timeZone: MAPUTO_TIME_ZONE,
        day: "2-digit",
        month: "short",
      }),
      businesses: 0,
      users: 0,
      listings: 0,
      requests: 0,
    };
  });
  const dayMap = new Map(days.map((day) => [day.key, day]));
  const addActivity = (rows: { created_at: string }[] | null, key: "businesses" | "users" | "listings" | "requests") => {
    for (const row of rows ?? []) {
      const bucket = dayMap.get(dateKey(new Date(row.created_at)));
      if (bucket) bucket[key] += 1;
    }
  };
  addActivity(businessActivity, "businesses");
  addActivity(userActivity, "users");
  addActivity(listingActivity, "listings");
  addActivity(requestActivity, "requests");

  const maxActivity = Math.max(1, ...days.map((day) => day.businesses + day.users + day.listings + day.requests));

  const metrics = [
    { label: "Empresas registadas", total: totalBusinesses, hint: "total na plataforma", symbol: "EM", tone: "teal", href: "/dashboard/admin/empresas" },
    { label: "Utilizadores", total: totalUsers, hint: "total na plataforma", symbol: "US", tone: "blue", href: "/dashboard/admin/usuarios" },
    { label: "Ofertas no marketplace", total: totalListings, hint: "total no inventário", symbol: "OF", tone: "violet", href: "/dashboard/admin/ofertas" },
    { label: "Pedidos de serviço", total: totalRequests, hint: "total registado", symbol: "PS", tone: "orange", href: "#pedidos-servico" },
  ] as const;

  return (
    <section className={styles.analytics} aria-label="Painel analítico de gestão">
      <header className={styles.header}>
        <div>
          <span className="dashboard-kicker">VISÃO EXECUTIVA · SUPER ADMIN</span>
          <h1>Visão geral da plataforma</h1>
          <p>Indicadores para acompanhar crescimento, actividade e pontos que exigem decisão.</p>
        </div>
        <div className={styles.period}><span className={styles.liveDot} /> Tendência de 14 dias <small>Dados do último carregamento</small></div>
      </header>

      <div className={styles.metrics}>
        {metrics.map((metric) => (
          <a className={styles.metric} href={metric.href} key={metric.label}>
            <div className={styles.metricTop}><span>{metric.label}</span><span className={`${styles.metricIcon} ${styles[metric.tone]}`}>{metric.symbol}</span></div>
            <strong>{metric.total === null ? "n/d" : formatNumber(metric.total)}</strong>
            <div className={styles.metricBottom}><span>{metric.hint}</span></div>
          </a>
        ))}
      </div>

      <div className={styles.insightsGrid}>
        <section className={styles.panel}>
          <div className={styles.panelHead}>
            <div><span className="dashboard-kicker">ACTIVIDADE RECENTE</span><h2>Movimento da plataforma</h2><p>Registos diários nos últimos 14 dias.</p></div>
            <span className={styles.chartBadge}>14 dias</span>
          </div>
          <div className={styles.chartLegend}>
            <span><i className={styles.legendUsers} /> Utilizadores</span>
            <span><i className={styles.legendBusinesses} /> Empresas</span>
            <span><i className={styles.legendListings} /> Ofertas</span>
            <span><i className={styles.legendRequests} /> Pedidos</span>
          </div>
          {activityError ? <div className={styles.chartFootnote} role="alert">A actividade diária não está disponível porque uma ou mais consultas falharam. Não é apresentado um gráfico de zeros.</div> : <div className={styles.chart} role="img" aria-label="Gráfico de barras da actividade diária por utilizadores, empresas, ofertas e pedidos">
            {days.map((day) => {
              const total = day.businesses + day.users + day.listings + day.requests;
              const userHeight = (day.users / maxActivity) * 100;
              const businessHeight = (day.businesses / maxActivity) * 100;
              const listingHeight = (day.listings / maxActivity) * 100;
              const requestHeight = (day.requests / maxActivity) * 100;
              return <div className={styles.barColumn} key={day.key} title={`${day.label}: ${total} registos`}>
                <div className={styles.barTrack}>
                  <span className={styles.barUsers} style={{ height: `${userHeight}%` }} />
                  <span className={styles.barBusinesses} style={{ height: `${businessHeight}%` }} />
                  <span className={styles.barListings} style={{ height: `${listingHeight}%` }} />
                  <span className={styles.barRequests} style={{ height: `${requestHeight}%` }} />
                </div>
                <small>{day.label}</small>
              </div>;
            })}
          </div>}
          <p className={styles.chartFootnote}>O gráfico mostra novos registos por dia; não representa utilizadores activos nem visitas. As datas seguem o fuso horário de Moçambique.</p>
        </section>
      </div>
      <section className={styles.panel}>
        <div className={styles.panelHead}>
          <div><span className="dashboard-kicker">INTELIGÊNCIA DE DESEMPENHO</span><h2>Interacções e conversões</h2><p>Eventos confirmados e participações registadas nos últimos 30 dias.</p></div>
          <span className={styles.chartBadge}>30 dias</span>
        </div>
        <div className={styles.performanceGrid}>
          {performanceMetrics.map((metric) => (
            <div className={styles.performanceMetric} key={metric.label}>
              <span>{metric.label}</span>
              <strong>{metric.value === null ? "n/d" : formatNumber(metric.value)}</strong>
              <small>{metric.hint}</small>
            </div>
          ))}
        </div>
        <p className={styles.chartFootnote}>Os números representam apenas eventos efectivamente registados, não estimativas de visitas ou alcance. A recolha de pesquisas começa nesta versão, sem histórico retroactivo. “n/d” indica que a consulta não devolveu um valor. O CTR só é calculado quando existem impressões registadas.</p>
      </section>
    </section>
  );
}
