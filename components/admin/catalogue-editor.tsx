import { adPlacementOptions, billingLabels, catalogueKinds, placementLabel, type CatalogueKind } from "@/lib/admin/catalogue";
import { saveCatalogueItem } from "@/lib/admin/catalogue-actions";
import styles from "@/components/operations.module.css";

export type CatalogueRow = {
  id: string; name: string; code: string; description: string | null; active: boolean; price: number | null; credits: number | null;
  duration: number | null; capacity: number | null; surface: string | null; slot: string | null; billing: string | null; category: string | null;
};
export type CatalogueAudit = { id: string; item_id: string; action: string; reason: string; created_at: string; actor_user_id: string | null; old_data: Record<string, unknown> | null; new_data: Record<string, unknown> | null };

export const catalogueMessages: Record<string, string> = {
  success: "Alteração guardada e registada no histórico.",
  invalid: "Verifique os campos obrigatórios e a justificação (mínimo 8 caracteres).",
  code: "O código só pode ter letras, números, hífen e sublinhado.",
  price: "Indique um preço válido, maior do que zero e com até duas casas decimais.",
  place: "O espaço de um formato existente não pode mudar. Crie um formato novo e desactive este.",
  duplicate: "Já existe um registo com esse código ou nome.",
  unchanged: "Não houve alterações para guardar.",
  error: "Não foi possível guardar. Actualize a página e tente novamente.",
};

function Fields({ kind, row }: { kind: CatalogueKind; row?: CatalogueRow }) {
  const isAd = kind === "BUSINESS_AD" || kind === "PARTNER_AD";
  return <>
    <label>Nome<input name="name" required minLength={2} maxLength={160} defaultValue={row?.name} /></label>
    {row ? null : <label>Código (definitivo)<input name="code" required maxLength={80} pattern="[A-Za-z0-9]+([_\-][A-Za-z0-9]+)*" placeholder={kind === "SERVICE" || kind === "CATEGORY" ? "ex.: estudo-de-mercado" : "ex.: DESTAQUE_7"} /></label>}
    {kind === "SERVICE" ? <>
      <label>Categoria<input name="category" required maxLength={120} defaultValue={row?.category ?? ""} /></label>
      <label>Cobrança<select name="billing" defaultValue={row?.billing ?? "ONE_TIME"}>{Object.entries(billingLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select></label>
    </> : null}
    {isAd ? row
      ? <><input type="hidden" name="place" value={`${row.surface}|${row.slot}`} /><label>Espaço<input value={placementLabel(row.surface, row.slot)} readOnly /></label></>
      : <label>Espaço (definitivo)<select name="place" required defaultValue=""><option value="" disabled>Escolher espaço</option>{adPlacementOptions.map((option) => <option key={option.value} value={option.value}>{option.label}</option>)}</select></label> : null}
    {kind !== "CATEGORY" ? <label>{kind === "PLAN" ? "Mensalidade (MZN)" : "Preço (MZN)"}{["SERVICE", "CREDIT_PACKAGE", "BUSINESS_AD"].includes(kind) ? <small> antes da taxa definida em Facturas e exportação</small> : null}<input name="price" inputMode="decimal" required={kind !== "SERVICE"} defaultValue={row?.price ?? ""} placeholder={kind === "SERVICE" ? "Vazio só para «Sob orçamento»" : undefined} /></label> : null}
    {kind === "CREDIT_PACKAGE" || kind === "BUSINESS_AD" ? <label>{kind === "BUSINESS_AD" ? "Preço em créditos" : "Créditos incluídos"}<input name="credits" type="number" min={1} required defaultValue={row?.credits ?? ""} /></label> : null}
    {isAd || kind === "SERVICE" ? <label>Duração (dias){kind === "SERVICE" ? " · opcional" : ""}<input name="duration_days" type="number" min={1} max={isAd ? 365 : 3660} required={isAd} defaultValue={row?.duration ?? ""} /></label> : null}
    {isAd ? <label>Campanhas em simultâneo<input name="capacity" type="number" min={1} max={1000} required defaultValue={row?.capacity ?? 1} /></label> : null}
    {kind !== "CREDIT_PACKAGE" && kind !== "CATEGORY" ? <label className={styles.wide}>Descrição<textarea name="description" maxLength={4000} required={kind === "SERVICE" || kind === "PARTNER_AD"} defaultValue={row?.description ?? ""} /></label> : null}
    {kind !== "CATEGORY" ? <label>Disponibilidade<select name="active" defaultValue={row?.active === false ? "false" : "true"}><option value="true">À venda</option><option value="false">Fora de venda</option></select></label> : null}
    <label className={kind === "CATEGORY" ? styles.wide : undefined}>Justificação<input name="reason" required minLength={8} maxLength={500} placeholder="Motivo da alteração" /></label>
  </>;
}

const money = (value: number | null) => value === null ? "Sob orçamento" : `${Number(value).toLocaleString("pt-MZ", { minimumFractionDigits: 2, maximumFractionDigits: 2, useGrouping: "always" })} MZN`;
const auditFields: Record<string, string> = { name: "nome", description: "descrição", price: "preço", price_mzn: "preço", direct_price_mzn: "preço", monthly_price: "mensalidade", credit_price: "créditos", credit_volume: "créditos", duration_days: "duração", default_term_days: "duração", capacity: "capacidade", active: "disponibilidade", billing: "cobrança", category: "categoria" };

function auditSummary(event: CatalogueAudit): string {
  if (!event.old_data || !event.new_data) return "Registo criado";
  const show = (value: unknown) => value === true ? "à venda" : value === false ? "fora de venda" : value === null || value === undefined ? "—" : String(value).slice(0, 80);
  return Object.keys(auditFields).filter((key) => key in event.new_data! && event.old_data![key] !== event.new_data![key])
    .map((key) => `${auditFields[key]}: ${show(event.old_data![key])} → ${show(event.new_data![key])}`).join(" · ") || "Registo actualizado";
}

export function CatalogueEditor({ kind, rows, audit, actorName, error }: { kind: CatalogueKind; rows: CatalogueRow[]; audit: CatalogueAudit[]; actorName: (id: string | null) => string; error: boolean }) {
  const { label, singular } = catalogueKinds[kind];
  return <>
    <section className={styles.panel} aria-labelledby="catalogue-new"><details className={styles.details}><summary id="catalogue-new">Adicionar {singular}</summary>
      <form action={saveCatalogueItem} className={styles.form}><input type="hidden" name="kind" value={kind} /><Fields kind={kind} /><div className={styles.actions}><button className="btn primary" type="submit">Adicionar</button></div></form>
    </details></section>
    <section className={styles.panel} aria-labelledby="catalogue-list"><h2 id="catalogue-list">{label}</h2>
      {error ? <p role="alert">Não foi possível carregar os registos. A lista não deve ser entendida como vazia.</p> : rows.length ? <div className={styles.list}>{rows.map((row) => {
        const history = audit.filter((event) => event.item_id === row.id);
        return <article className={styles.item} key={row.id}>
          <div className={styles.itemHead}><div><h3>{row.name}</h3><small>{[row.code, row.billing ? billingLabels[row.billing] : null, row.surface ? placementLabel(row.surface, row.slot) : null, row.duration ? `${row.duration} dias` : null, row.credits ? `${row.credits.toLocaleString("pt-MZ")} créditos` : null].filter(Boolean).join(" · ")}</small></div>
            {kind === "CATEGORY" ? null : <span className={styles.status} data-tone={row.active ? "success" : undefined}>{money(row.price)}{row.active ? "" : " · fora de venda"}</span>}</div>
          <details className={styles.details}><summary>Editar</summary><form action={saveCatalogueItem} className={styles.form}><input type="hidden" name="kind" value={kind} /><input type="hidden" name="id" value={row.id} /><Fields kind={kind} row={row} /><div className={styles.actions}><button className="btn primary" type="submit">Guardar</button></div></form></details>
          {history.length ? <details className={styles.details}><summary>Histórico ({history.length})</summary><ol className={styles.history}>{history.map((event) => <li key={event.id}><strong>{auditSummary(event)}</strong> <small>{actorName(event.actor_user_id)} · {new Date(event.created_at).toLocaleString("pt-MZ", { timeZone: "Africa/Maputo" })}</small><p>{event.reason}</p></li>)}</ol></details> : null}
        </article>;
      })}</div> : <p>Ainda não existem registos.</p>}
    </section>
  </>;
}
