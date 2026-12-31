import type { SupabaseClient } from "@supabase/supabase-js";
import type { CatalogueAudit, CatalogueRow } from "@/components/admin/catalogue-editor";
import { catalogueKinds, type CatalogueKind } from "@/lib/admin/catalogue";

type Raw = Record<string, string | number | boolean | null>;
const number = (value: Raw[string] | undefined) => value === null || value === undefined ? null : Number(value);
const string = (value: Raw[string] | undefined) => typeof value === "string" ? value : null;

export async function readCatalogue(supabase: SupabaseClient, kind: CatalogueKind) {
  const [{ data, error }, { data: auditRows }] = await Promise.all([
    supabase.from(catalogueKinds[kind].table).select("*").order("name").limit(500),
    supabase.from("platform_catalogue_audit_log").select("id,item_id,action,reason,created_at,actor_user_id,old_data,new_data").eq("kind", kind).order("created_at", { ascending: false }).limit(300),
  ]);
  const rows: CatalogueRow[] = ((data ?? []) as Raw[]).map((row) => ({
    id: String(row.id), name: String(row.name), code: String(row.code ?? row.slug ?? ""), description: string(row.description), active: row.active !== false,
    price: number(row.price ?? row.price_mzn ?? row.direct_price_mzn ?? row.monthly_price),
    credits: number(row.credit_volume ?? row.credit_price), duration: number(row.duration_days ?? row.default_term_days), capacity: number(row.capacity),
    surface: string(kind === "BUSINESS_AD" ? row.placement : row.surface), slot: string(row.slot), billing: string(row.billing), category: string(row.category),
  }));
  const audit = (auditRows ?? []) as CatalogueAudit[];
  const actorIds = [...new Set(audit.map((event) => event.actor_user_id).filter((id): id is string => Boolean(id)))].slice(0, 200);
  const { data: actors } = actorIds.length ? await supabase.rpc("admin_resolve_user_identities", { p_user_ids: actorIds }) : { data: [] };
  const names = new Map<string, string>((actors ?? []).map((actor: { user_id: string; full_name: string | null; email: string | null }) => [actor.user_id, actor.full_name || actor.email || "Equipa interna"]));
  return { rows, audit, error: Boolean(error), actorName: (id: string | null) => (id && names.get(id)) || "Equipa interna" };
}
