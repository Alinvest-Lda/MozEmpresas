export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import styles from "@/components/operations.module.css";
import { saveTrustSetting, setServiceConfigurationFlag } from "@/lib/admin/trust-actions";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
import { dateLabel, priceLabel, trustErrorMessage, trustKinds, type TrustKind } from "@/lib/businesses/trust";

type Service = { id: string; name: string; price: number | null; billing: string; active: boolean; is_configuration: boolean };

export default async function TrustSettingsPage({ searchParams }: { searchParams?: Promise<{ ok?: string; erro?: string }> }) {
  const params = searchParams ? await searchParams : {};
  const { supabase, authorized } = await getPlatformPermissionContext("commercial.manage");
  if (!authorized) redirect("/dashboard/admin");
  const [{ data: settings, error }, { data: services, error: servicesError }, { data: audit }] = await Promise.all([
    supabase.from("business_trust_settings").select("kind,id,service_id,checklist,validity_days"),
    supabase.from("platform_services").select("id,name,price,billing,active,is_configuration").order("name"),
    supabase.from("platform_catalogue_audit_log").select("id,item_id,reason,created_at").eq("kind", "TRUST_SETTING").order("created_at", { ascending: false }).limit(30),
  ]);
  const catalogue = (services ?? []) as Service[];
  const eligible = catalogue.filter((service) => service.billing === "ONE_TIME" && Number(service.price) > 0 && !service.is_configuration);
  const mapped = new Set((settings ?? []).map((item) => item.service_id));

  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div className="dashboard-welcome"><span className="dashboard-kicker">Verificação e dossiers</span><h1>Definições</h1><p>Escolha o serviço do catálogo que cobra cada pedido, os documentos exigidos e a validade. Enquanto não houver serviço, as empresas não podem fazer pedidos.</p></div><Link className="btn" href="/dashboard/admin/catalogo?tipo=SERVICE">Catálogo e preços</Link></header>
    {params.erro ? <p role="alert" className="form-error">{trustErrorMessage(params.erro)}</p> : params.ok ? <p role="status" className="account-success">Alteração guardada e registada no histórico.</p> : null}
    {error || servicesError ? <p role="alert" className="notice">Não foi possível carregar as definições. Não faça alterações sem actualizar a página.</p> : (Object.keys(trustKinds) as TrustKind[]).map((kind) => {
      const setting = settings?.find((item) => item.kind === kind);
      const current = catalogue.find((service) => service.id === setting?.service_id);
      const history = (audit ?? []).filter((event) => event.item_id === setting?.id);
      return <section className={styles.panel} key={kind} aria-labelledby={"setting-" + kind}>
        <div className={styles.itemHead}><h2 id={"setting-" + kind}>{trustKinds[kind].request}</h2><span className={styles.status} data-tone={current?.active ? "success" : "warning"}>{current ? current.active ? priceLabel(current.price) : "Serviço fora de venda" : "Indisponível"}</span></div>
        <form action={saveTrustSetting} className={styles.form}><input type="hidden" name="kind" value={kind} />
          <label>Serviço do catálogo<select name="serviceId" defaultValue={setting?.service_id ?? ""}><option value="">Nenhum (indisponível)</option>{eligible.filter((service) => service.id === setting?.service_id || !mapped.has(service.id)).map((service) => <option key={service.id} value={service.id}>{service.name} · {priceLabel(service.price)}</option>)}</select></label>
          {kind === "DOSSIER" ? null : <label>Validade em dias (vazio: sem prazo)<input name="validityDays" type="number" min={1} max={3660} defaultValue={setting?.validity_days ?? ""} /></label>}
          <label className={styles.wide}>Documentos exigidos (um por linha)<textarea name="checklist" rows={6} defaultValue={setting?.checklist.join("\n")} /></label>
          <label className={styles.wide}>Justificação<input name="reason" required minLength={8} maxLength={500} /></label>
          <div className={styles.actions}><button className="btn primary" type="submit">Guardar</button></div>
        </form>
        <p className={styles.hint}>A alteração aplica-se aos pedidos novos. Os pedidos em curso mantêm a lista com que começaram.</p>
        {history.length ? <details className={styles.details}><summary>Histórico ({history.length})</summary><ol className={styles.history}>{history.map((event) => <li key={event.id}>{event.reason} <small>{dateLabel(event.created_at, true)}</small></li>)}</ol></details> : null}
      </section>;
    })}
    <section className={styles.panel} aria-labelledby="free-services"><h2 id="free-services">Serviços de configuração</h2><p>Os serviços marcados não têm custo para empresas parceiras, patrocinadoras e do grupo proprietário. As restantes empresas continuam a pagar o preço do catálogo.</p>
      <div className={styles.list}>{catalogue.filter((service) => !mapped.has(service.id)).map((service) => <details className={styles.details} key={service.id}><summary>{service.name} · {service.is_configuration ? "configuração sem custo para empresas isentas" : "pago por todas as empresas"}</summary><form action={setServiceConfigurationFlag} className={styles.form}><input type="hidden" name="serviceId" value={service.id} /><input type="hidden" name="isConfiguration" value={service.is_configuration ? "false" : "true"} /><label>Justificação<input name="reason" required minLength={8} maxLength={500} /></label><div className={styles.actions}><button className="btn" type="submit">{service.is_configuration ? "Deixar de ser configuração" : "Marcar como configuração"}</button></div></form></details>)}</div>
    </section>
  </div></main>;
}
