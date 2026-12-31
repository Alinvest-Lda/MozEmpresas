import { AD_SURFACES, AD_SURFACE_SLOTS } from "@/lib/advertising/placements";

export const catalogueKinds = {
  SERVICE: { label: "Serviços", singular: "serviço", table: "platform_services" },
  CREDIT_PACKAGE: { label: "Pacotes de créditos", singular: "pacote de créditos", table: "credit_packages" },
  BUSINESS_AD: { label: "Publicidade para empresas", singular: "formato de publicidade", table: "ad_products" },
  PARTNER_AD: { label: "Publicidade para parceiros", singular: "formato para parceiros", table: "partner_ad_products" },
  PLAN: { label: "Planos", singular: "plano", table: "platform_plans" },
  CATEGORY: { label: "Categorias", singular: "categoria", table: "business_categories" },
} as const;
export type CatalogueKind = keyof typeof catalogueKinds;

export function isCatalogueKind(value: string): value is CatalogueKind {
  return Object.hasOwn(catalogueKinds, value);
}

export const billingLabels: Record<string, string> = { ONE_TIME: "Pagamento único", MONTHLY: "Mensal", ANNUAL: "Anual", QUOTE: "Sob orçamento" };

const placementOptions = AD_SURFACES.flatMap(([surface, surfaceLabel]) =>
  AD_SURFACE_SLOTS[surface].map(([slot, slotLabel]) => ({ value: `${surface}|${slot}`, label: `${surfaceLabel} · ${slotLabel}` })));
export const adPlacementOptions = placementOptions;

export function placementLabel(surface: string | null, slot: string | null): string {
  return placementOptions.find((option) => option.value === `${surface}|${slot}`)?.label ?? [surface, slot].filter(Boolean).join(" · ");
}

/** Accepts "1500", "1 500,50" or "1500.50"; anything ambiguous is refused rather than guessed. */
export function normalizePrice(value: string): string | null {
  const compact = value.replace(/[\s\u00a0]/g, "").replace(",", ".");
  return /^\d{1,10}(\.\d{1,2})?$/.test(compact) ? compact : null;
}

/** Shapes a form into the payload of admin_save_catalogue_item; returns null when a field is malformed. */
export function buildCataloguePayload(formData: FormData): Record<string, string | boolean> | null {
  const text = (name: string) => { const value = formData.get(name); return typeof value === "string" ? value.trim() : ""; };
  const payload: Record<string, string | boolean> = { name: text("name"), active: text("active") !== "false" };
  for (const field of ["code", "description", "category", "billing"]) if (text(field)) payload[field] = text(field);
  for (const field of ["credits", "duration_days", "capacity"]) {
    const value = text(field);
    if (!value) continue;
    if (!/^\d{1,7}$/.test(value)) return null;
    payload[field] = value;
  }
  if (text("price")) {
    const price = normalizePrice(text("price"));
    if (!price) return null;
    payload.price = price;
  }
  if (text("place")) {
    const [surface, slot] = text("place").split("|");
    if (!surface || !slot) return null;
    payload.surface = surface;
    payload.slot = slot;
  }
  return payload;
}
