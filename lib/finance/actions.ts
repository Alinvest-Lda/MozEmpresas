"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireNormalAccount } from "@/lib/auth/access";
import { getSuperAdminContext } from "@/lib/auth/super-admin";

const optional = (max: number) => z.string().trim().max(max).transform((value) => value || null);
const party = z.object({
  legal_name: z.string().trim().min(2).max(200),
  nuit: z.string().transform((value) => value.replace(/\s/g, "")).pipe(z.string().regex(/^\d{9}$/)),
  address: optional(300),
  email: z.union([z.literal("").transform(() => null), z.string().trim().email().max(200)]),
});
const field = (formData: FormData, name: string) => String(formData.get(name) ?? "");
const partyFields = (formData: FormData) => ({
  legal_name: field(formData, "legal_name"), nuit: field(formData, "nuit"), address: field(formData, "address"), email: field(formData, "email").trim(),
});

export async function saveBusinessBilling(formData: FormData) {
  const { supabase } = await requireNormalAccount();
  const business = z.string().uuid().safeParse(formData.get("business_id"));
  const parsed = party.safeParse(partyFields(formData));
  if (!business.success || !parsed.success) redirect("/dashboard/financeiro?dados=invalidos#facturacao");
  const { error } = await supabase.from("business_billing_profiles").upsert(
    { business_id: business.data, ...parsed.data, updated_at: new Date().toISOString() }, { onConflict: "business_id" });
  revalidatePath("/dashboard/financeiro");
  redirect(`/dashboard/financeiro?dados=${error ? "erro" : "guardados"}#facturacao`);
}

export async function savePlatformBilling(formData: FormData) {
  const page = "/dashboard/admin/monetizacao/documentos?dados=";
  const { supabase, user, authorized } = await getSuperAdminContext();
  if (!user || !authorized) redirect("/dashboard/admin");
  const parsed = party.extend({ phone: optional(40), tax_note: optional(500), price_surcharge_percent: z.string().trim().transform((value) => Number((value || "0").replace(",", "."))).pipe(z.number().min(0).max(30).multipleOf(0.01)) }).safeParse({
    ...partyFields(formData), phone: field(formData, "phone"), tax_note: field(formData, "tax_note"), price_surcharge_percent: field(formData, "price_surcharge_percent"),
  });
  if (!parsed.success) redirect(page + "invalidos");
  const { error } = await supabase.from("platform_billing_settings").upsert(
    { id: true, ...parsed.data, updated_by: user.id, updated_at: new Date().toISOString() }, { onConflict: "id" });
  redirect(page + (error ? "erro" : "guardados"));
}
