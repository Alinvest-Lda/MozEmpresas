export const dynamic = "force-dynamic";

import Link from "next/link";
import { Input, Select } from "@/components/ui";
import styles from "./empresas.module.css";
import { getPlatformPermissionContext, hasCurrentPlatformPermission, getCurrentPlatformRole } from "@/lib/auth/platform-permissions";
import { archiveBusiness, restoreBusiness, setBusinessSpecialTag, setBusinessVisibility, transferBusinessOwnership } from "@/lib/admin/business-governance-actions";
import { adminTagLabels, dateLabel, isTagActive, tagStatusLabels } from "@/lib/businesses/trust";
import { redirect } from "next/navigation";

type TagRow = { business_id: string; tag_key: string; status: string; expires_at: string | null };
type SearchParams = Promise<{ q?: string; visibilidade?: string; classificacao?: string; result?: string; page?: string }>;

export default async function AdminBusinessesPage({ searchParams }: { searchParams?: SearchParams }) {
  const params = await searchParams;
  const q = (params?.q ?? "").trim().slice(0, 120);
  const visibility = ["publica", "privada", "arquivada"].includes(params?.visibilidade ?? "")
    ? params?.visibilidade ?? ""
    : "";
  const result = params?.result ?? "";
  const pageNumber = Math.max(1, Math.min(10000, Number.parseInt(params?.page ?? "1", 10) || 1));
  const pageSize = 30;
  const { supabase, authorized } = await getPlatformPermissionContext("businesses.view");
  if (!authorized) redirect("/dashboard/admin");
  const [canManage, role] = await Promise.all([hasCurrentPlatformPermission("businesses.manage"), getCurrentPlatformRole()]);
  const isSuperAdmin = role === "super_admin";

  // The database shows the internal owner classification to super administrators only.
  const tagKeys = Object.keys(adminTagLabels).filter((key) => key !== "owner" || isSuperAdmin);
  const classification = tagKeys.includes(params?.classificacao ?? "") || params?.classificacao === "nenhuma" ? params?.classificacao ?? "" : "";

  const { data: auditRows, error: auditError } = await supabase.rpc("admin_list_business_audit", { p_business_id:null,p_limit:100 });
  const resultMessages:Record<string,string>={ "special-tag-updated":"Classificação actualizada e registada.","tag-needs-request":"Esta classificação só fica activa com um pedido aprovado e válido em Verificação e dossiers.","tag-not-assigned":"A empresa não tem essa classificação.", "ownership-transferred":"Titularidade transferida e registada.","visibility-updated":"Visibilidade actualizada e registada.",archived:"Empresa arquivada; histórico preservado.",restored:"Empresa restaurada como privada.",invalid:"Dados inválidos ou justificação insuficiente.",forbidden:"Operação não autorizada.","not-found":"Empresa não encontrada.","owner-inactive":"O novo titular deve ter conta activa.",unchanged:"Não houve alteração.","owner-email-not-found":"Não foi encontrada uma conta activa com esse email.","owner-email-ambiguous":"O email indicado corresponde a mais de uma conta; confirme o endereço completo.","operation-failed":"Não foi possível concluir a operação." };
  const columns = "id,name,slug,location,phone,email,is_public,created_at,archived_at,owner_id,business_categories(name)";
  let query = supabase
    .from("businesses")
    .select((columns + (classification === "nenhuma" ? ",business_special_tags(tag_key)" : classification ? ",business_special_tags!inner(tag_key)" : "")) as typeof columns, { count: "exact" })
    .order("created_at", { ascending: false });

  if (q) {
    const safeQuery = q.replace(/[%,_]/g, " ").trim();
    if (safeQuery) query = query.ilike("name", `%${safeQuery}%`);
  }
  const nowIso = new Date().toISOString();
  if (classification) query = query.eq("business_special_tags.status", "active").or(`expires_at.is.null,expires_at.gt.${nowIso}`, { referencedTable: "business_special_tags" });
  if (classification === "nenhuma") query = query.is("business_special_tags", null);
  else if (classification) query = query.eq("business_special_tags.tag_key", classification);
  if (visibility === "publica") query = query.eq("is_public", true).is("archived_at", null);
  if (visibility === "privada") query = query.eq("is_public", false).is("archived_at", null);
  if (visibility === "arquivada") query = query.not("archived_at", "is", null);

  let currentPage = pageNumber;
  let from = (currentPage - 1) * pageSize;
  let { data: businesses, count, error } = await query.range(from, from + pageSize - 1);
  const total = count ?? 0;
  const pageCount = Math.max(1, Math.ceil(total / pageSize));
  if (currentPage > pageCount) {
    currentPage = pageCount;
    from = (currentPage - 1) * pageSize;
    ({ data: businesses, count, error } = await query.range(from, from + pageSize - 1));
  }
  const businessIds = (businesses ?? []).map((business) => business.id);
  const [{ data: tagRows, error: tagsError }, { data: tagEvents }] = await Promise.all([
    businessIds.length ? supabase.from("business_special_tags").select("business_id,tag_key,status,expires_at").in("business_id", businessIds) : Promise.resolve({ data: [] as TagRow[], error: null }),
    isSuperAdmin ? supabase.from("business_special_tag_events").select("id,tag_key,new_status,reason,actor_user_id,occurred_at,businesses(name)").order("occurred_at", { ascending: false }).limit(50) : Promise.resolve({ data: [] }),
  ]);
  const tagsOf = (id: string) => ((tagRows ?? []) as TagRow[]).filter((tag) => tag.business_id === id);
  const identityIds = [...new Set([
    ...(businesses ?? []).map((business) => business.owner_id),
    ...(auditRows ?? []).flatMap((event: any) => [event.actor_user_id, event.old_owner_id, event.new_owner_id]),
    ...(tagEvents ?? []).map((event) => event.actor_user_id),
  ].filter(Boolean))] as string[];
  const identityBatches = Array.from({ length: Math.ceil(identityIds.length / 200) }, (_, index) => identityIds.slice(index * 200, index * 200 + 200));
  const identityResults = await Promise.all(identityBatches.map((ids) => supabase.rpc("admin_resolve_user_identities", { p_user_ids: ids })));
  const identitiesError = identityResults.some((batch) => batch.error);
  const identities = new Map<string, { full_name: string | null; email: string | null }>(identityResults.flatMap((batch) => (batch.data ?? []).map((row: any) => [row.user_id, row] as const)));
  const personName = (id: string | null) => id ? identities.get(id)?.full_name || identities.get(id)?.email || "Conta removida" : "Sistema";
  const filterParams = new URLSearchParams();
  if (q) filterParams.set("q", q);
  if (visibility) filterParams.set("visibilidade", visibility);
  if (classification) filterParams.set("classificacao", classification);
  const queryString = filterParams.toString();
  const pageHref = (number: number) => "/dashboard/admin/empresas?" + [queryString, "page=" + number].filter(Boolean).join("&");

  return (
    <main className={`dashboard-main admin-workspace ${styles.page}`}>
      <div className={`dashboard-content ${styles.content}`}>
        <header className={styles.hero}>
          <div className={styles.heroCopy}>
            <span className={styles.eyebrow}>Gestão do directório</span>
            <h1>Empresas</h1>
            <p>Explore os perfis empresariais, confira os seus dados principais e controle a presença de cada empresa no directório público.</p>
          </div>
          <div className={styles.heroSummary}>
            <span className={styles.summaryLabel}>Resultados desta consulta</span>
            <strong>{error ? "—" : (count ?? businesses?.length ?? 0).toLocaleString("pt-MZ")}</strong>
            <span className={styles.summaryCaption}>empresas encontradas</span>
            <span className={styles.summaryRule} />
            <span className={styles.summaryFoot}>A consulta apresenta 30 registos por página.</span>
          </div>
          <span className={styles.heroDecoration} aria-hidden="true">M</span>
        </header>

        {identitiesError ? <div className="notice" role="alert">A consulta de titulares falhou. Os nomes e emails de titular apresentados podem estar indisponíveis; os dados de empresa continuam sujeitos ao estado da consulta principal.</div> : null}
        {result && resultMessages[result] ? <div className={styles.notice} role="status">{resultMessages[result]}</div> : null}

        <section className={styles.directory} aria-labelledby="business-directory-title">
          <div className={styles.sectionHead}>
            <div>
              <h2 id="business-directory-title">Directório empresarial</h2>
              <p>Consulte os dados principais e a visibilidade dos registos. A lista é paginada, com 30 empresas por página.</p>
            </div>
          </div>

          <form className={styles.filters} method="get">
            <label className={styles.searchField}>
              <span>Pesquisar empresa</span>
              <Input name="q" defaultValue={q} maxLength={120} placeholder="Nome da empresa" />
            </label>
            <label>
              <span>Estado no directório</span>
              <Select name="visibilidade" defaultValue={visibility}>
                <option value="">Todas as empresas</option>
                <option value="publica">Públicas</option>
                <option value="privada">Privadas</option>
                <option value="arquivada">Arquivadas</option>
              </Select>
            </label>
            <label>
              <span>Classificação</span>
              <Select name="classificacao" defaultValue={classification}>
                <option value="">Todas</option>
                {tagKeys.map((key) => <option key={key} value={key}>{adminTagLabels[key]}</option>)}
                <option value="nenhuma">Sem classificação activa</option>
              </Select>
            </label>
            <div className={styles.filterActions}>
              <button className="btn primary" type="submit">Pesquisar</button>
              {q || visibility || classification ? <Link className="btn" href="/dashboard/admin/empresas">Limpar filtros</Link> : null}
            </div>
          </form>

          {error ? <div className="notice" role="alert">Não foi possível carregar as empresas. Verifique as permissões da base de dados e tente novamente.</div> : businesses?.length ? (
            <>
              <div className={styles.tableMeta}>
                <span>A mostrar <strong>{from + 1}–{from + businesses.length}</strong> de <strong>{total.toLocaleString("pt-MZ")}</strong> empresas correspondentes</span>
                <span>{pageSize} registos por página</span>
              </div>
              <div className={styles.tableWrap}>
                <table className={styles.table}>
                  <thead><tr>
                    <th>Empresa</th>
                    <th>Categoria</th>
                    <th>Classificação</th>
                    <th>Titular</th>
                    <th>Visibilidade</th>
                    <th>Localização e contactos</th>
                    <th>Registo</th>
                    <th>Acção</th>
                  </tr></thead>
                  <tbody>
                    {businesses.map((business) => {
                      const category = Array.isArray(business.business_categories) ? business.business_categories[0] : business.business_categories;
                      const archived = Boolean(business.archived_at);
                      return <tr key={business.id}>
                        <td>
                          <div className={styles.businessCell}>
                            <span className={styles.businessMark}>{(business.name?.trim() || "?").slice(0, 1).toLocaleUpperCase("pt-MZ")}</span>
                            <span className={styles.businessInfo}>
                              <strong>{business.name || "Nome não indicado"}</strong>
                              <small title={business.id}>ID {business.id}</small>
                            </span>
                          </div>
                        </td>
                        <td><span className={styles.typeLabel}>{category?.name || "Não indicada"}</span></td>
                        <td><span className={styles.contactCell}>{tagsError ? <small>Indisponível</small> : tagsOf(business.id).length ? tagsOf(business.id).map((tag) => <small key={tag.tag_key}><strong>{adminTagLabels[tag.tag_key]}</strong> · {isTagActive(tag) ? "activa" : tag.status === "active" ? "expirada" : tagStatusLabels[tag.status]?.toLowerCase()}{tag.expires_at && tag.status === "active" ? ` até ${dateLabel(new Date(new Date(tag.expires_at).getTime() - 1000).toISOString())}` : ""}</small>) : <small>Sem classificação</small>}</span></td>
                        <td><span className={styles.contactCell}><strong>{identities.get(business.owner_id)?.full_name || "Titular não identificado"}</strong><small>{identities.get(business.owner_id)?.email || business.owner_id}</small></span></td>
                        <td><span className={`${styles.status} ${archived ? styles.statusCritical : business.is_public ? styles.statusActive : styles.statusNeutral}`}>{archived ? "Arquivada" : business.is_public ? "Pública" : "Privada"}</span></td>
                        <td>
                          <div className={styles.contactCell}>
                            <strong>{business.location || "Localização não indicada"}</strong>
                            <span>{business.email || business.phone || "Sem contactos indicados"}</span>
                            {business.email && business.phone ? <small>{business.phone}</small> : null}
                          </div>
                        </td>
                        <td><span className={styles.date}>{new Date(business.created_at).toLocaleDateString("pt-MZ")}</span></td>
                        <td>{canManage ? <details><summary>Gerir</summary><div className={styles.operations}>
<form action={setBusinessVisibility}><input type="hidden" name="businessId" value={business.id}/><Select name="isPublic" defaultValue={business.is_public?"true":"false"}><option value="true">Pública</option><option value="false">Privada</option></Select><input name="reason" minLength={8} maxLength={500} required placeholder="Justificação da visibilidade"/><button className="btn primary" type="submit" disabled={archived}>Guardar visibilidade</button></form>
{isSuperAdmin && !archived ? <form action={setBusinessSpecialTag}><input type="hidden" name="businessId" value={business.id}/><Select name="tagKey" aria-label="Classificação">{tagKeys.map((key) => <option key={key} value={key}>{adminTagLabels[key]}</option>)}</Select><Select name="status" aria-label="Estado da classificação">{Object.entries(tagStatusLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}</Select><input name="reason" minLength={8} maxLength={500} required placeholder="Justificação da classificação" aria-label="Justificação da classificação"/><button className="btn" type="submit">Guardar classificação</button></form> : null}
{isSuperAdmin ? <form action={transferBusinessOwnership}><input type="hidden" name="businessId" value={business.id}/><input name="newOwnerEmail" type="email" autoComplete="email" maxLength={254} required placeholder="Email da nova conta titular" aria-label="Email da nova conta titular"/><input name="reason" minLength={8} maxLength={500} required placeholder="Justificação da transferência" aria-label="Justificação da transferência"/><button className="btn" type="submit" disabled={archived}>Transferir titularidade</button></form> : null}
{archived?<form action={restoreBusiness}><input type="hidden" name="businessId" value={business.id}/><input name="reason" minLength={8} maxLength={500} required placeholder="Justificação da restauração"/><button className="btn" type="submit">Restaurar empresa</button></form>:<form action={archiveBusiness}><input type="hidden" name="businessId" value={business.id}/><input name="reason" minLength={8} maxLength={500} required placeholder="Justificação do arquivo"/><button className="btn" type="submit">Arquivar empresa</button></form>}
</div></details> : <span>Só consulta</span>}</td>
                      </tr>;
                    })}
                  </tbody>
                </table>
              </div>
              <nav className={styles.pagination} aria-label="Paginação">
                <span>Página {currentPage} de {pageCount}</span>
                <div>
                  {currentPage > 1 ? <Link className="btn" href={pageHref(currentPage - 1)}>← Anterior</Link> : <span className={styles.secondary}>← Anterior</span>}
                  {currentPage < pageCount ? <Link className="btn" href={pageHref(currentPage + 1)}>Seguinte →</Link> : <span className={styles.secondary}>Seguinte →</span>}
                </div>
              </nav>
            </>
          ) : <div className={styles.emptyState}><strong>{q || visibility || classification ? "Nenhuma empresa corresponde aos filtros." : "Ainda não existem empresas para apresentar."}</strong><span>Experimente alterar ou limpar os filtros de pesquisa.</span></div>}
        </section>
        {isSuperAdmin && tagEvents?.length ? <section className={styles.directory} aria-labelledby="business-tags-title"><div className={styles.sectionHead}><div><h2 id="business-tags-title">Histórico de classificações</h2><p>As 50 alterações mais recentes, incluindo as que resultam de pedidos aprovados.</p></div></div>
          <div className={styles.tableWrap}><table className={styles.table}><thead><tr><th>Data</th><th>Empresa</th><th>Classificação</th><th>Responsável</th><th>Justificação</th></tr></thead><tbody>{(tagEvents as any[]).map((event) => <tr key={event.id}><td>{dateLabel(event.occurred_at, true)}</td><td>{event.businesses?.name ?? "Empresa"}</td><td>{adminTagLabels[event.tag_key]} · {tagStatusLabels[event.new_status]}</td><td>{personName(event.actor_user_id)}</td><td>{event.reason}</td></tr>)}</tbody></table></div>
        </section> : null}
        <section className={styles.directory} aria-labelledby="business-audit-title">
<div className={styles.sectionHead}><div><h2 id="business-audit-title">Histórico de governação empresarial</h2><p>Transferências, visibilidade, arquivos e restaurações.</p></div></div>
{auditError?<div className="notice" role="alert">Não foi possível carregar o histórico.</div>:auditRows?.length?<div className={styles.tableWrap}><table className={styles.table}><thead><tr><th>Data</th><th>Empresa</th><th>Acção</th><th>Responsável</th><th>Alteração</th><th>Justificação</th></tr></thead><tbody>{auditRows.map((e:any)=><tr key={e.id}><td>{new Date(e.created_at).toLocaleString("pt-MZ")}</td><td>{e.business_name}</td><td>{({OWNERSHIP_TRANSFERRED:"Titularidade transferida",VISIBILITY_CHANGED:"Visibilidade alterada",BUSINESS_ARCHIVED:"Empresa arquivada",BUSINESS_RESTORED:"Empresa restaurada"} as Record<string,string>)[e.action]??e.action}</td><td>{personName(e.actor_user_id)}</td><td>{e.action==="OWNERSHIP_TRANSFERRED"?personName(e.old_owner_id)+" → "+personName(e.new_owner_id):e.action==="VISIBILITY_CHANGED"?(e.old_is_public?"Pública":"Privada")+" → "+(e.new_is_public?"Pública":"Privada"):e.action==="BUSINESS_ARCHIVED"?"Arquivada":"Restaurada"}</td><td>{e.reason}</td></tr>)}</tbody></table></div>:<div className={styles.emptyState}><strong>Sem operações administrativas registadas.</strong><span>As próximas alterações serão registadas aqui.</span></div>}
</section>
      </div>
    </main>
  );
}
