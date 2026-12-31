export const dynamic = "force-dynamic";

import { redirect } from "next/navigation";
import { CatalogueEditor, catalogueMessages } from "@/components/admin/catalogue-editor";
import { readCatalogue } from "@/lib/admin/catalogue-read";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";

export default async function CategoriesPage({ searchParams }: { searchParams?: Promise<{ result?: string }> }) {
  const params = searchParams ? await searchParams : {};
  const { supabase, authorized } = await getPlatformPermissionContext("businesses.manage");
  if (!authorized) redirect("/dashboard/admin");
  const catalogue = await readCatalogue(supabase, "CATEGORY");
  const notice = params.result ? catalogueMessages[params.result] : null;
  return <main className="dashboard-main admin-workspace"><div className="dashboard-content">
    <header className="dashboard-topbar"><div className="dashboard-welcome"><span className="dashboard-kicker">Conteúdo</span><h1>Categorias</h1><p>Actividades usadas para classificar e encontrar empresas e ofertas.</p></div></header>
    {notice ? <p role={params.result === "success" ? "status" : "alert"} className={params.result === "success" ? "account-success" : "form-error"}>{notice}</p> : null}
    <CatalogueEditor kind="CATEGORY" {...catalogue} />
  </div></main>;
}
