export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { CatalogueEditor, catalogueMessages } from "@/components/admin/catalogue-editor";
import { catalogueKinds, isCatalogueKind, type CatalogueKind } from "@/lib/admin/catalogue";
import { readCatalogue } from "@/lib/admin/catalogue-read";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
import styles from "@/components/operations.module.css";

export default async function CataloguePage({ searchParams }: { searchParams?: Promise<{ tipo?: string; result?: string }> }) {
  const params = searchParams ? await searchParams : {};
  const { supabase, authorized } = await getPlatformPermissionContext("commercial.manage");
  if (!authorized) redirect("/dashboard/admin");
  const requested = params.tipo ?? "";
  const kind: CatalogueKind = isCatalogueKind(requested) && requested !== "CATEGORY" ? requested : "SERVICE";
  const catalogue = await readCatalogue(supabase, kind);
  const notice = params.result ? catalogueMessages[params.result] : null;
  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div className="dashboard-welcome"><span className="dashboard-kicker">Comércio</span><h1>Catálogo e preços</h1><p>O que a ALINVEST vende no portal. Os preços novos aplicam-se às compras seguintes; as contratações existentes mantêm o valor acordado.</p></div></header>
    {notice ? <p role={params.result === "success" ? "status" : "alert"} className={params.result === "success" ? "account-success" : "form-error"}>{notice}</p> : null}
    <nav className="commerce-nav" aria-label="Secções do catálogo">{(Object.keys(catalogueKinds) as CatalogueKind[]).filter((value) => value !== "CATEGORY").map((value) => <Link key={value} href={"/dashboard/admin/catalogo?tipo=" + value} aria-current={value === kind ? "page" : undefined}>{catalogueKinds[value].label}</Link>)}</nav>
    {kind === "PLAN" ? <p className={styles.hint}>Os planos são apresentados como informação. Ainda não existe subscrição de planos no portal.</p> : null}
    <CatalogueEditor kind={kind} {...catalogue} />
  </div></main>;
}
