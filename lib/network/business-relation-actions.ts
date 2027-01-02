"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";
import { canManageBusiness } from "@/lib/businesses/permissions";
import { isRelationState } from "@/lib/network/relation-states";

async function actor() {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const { data: profile } = await supabase.from("profiles").select("account_status").eq("id", user.id).maybeSingle();
  if (profile?.account_status !== "ACTIVE") redirect("/dashboard/conta?inactive=1");
  return { supabase, user };
}

const contactSchema = z.object({
  businessId: z.string().uuid(),
  fullName: z.string().trim().min(2).max(160),
  organization: z.string().trim().max(160).optional(),
  position: z.string().trim().max(160).optional(),
  email: z.string().trim().max(254).email().or(z.literal("")).optional(),
  phone: z.string().trim().max(40).optional(),
  source: z.string().trim().max(120).optional(),
  assignedTo: z.string().uuid().or(z.literal("")).optional(),
  notes: z.string().trim().max(4000).optional(),
});

function maputoDateTime(value: string): string | null {
  if (!value) return null;
  const match = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$/.exec(value);
  if (!match) return null;
  const [, year, month, day, hour, minute] = match;
  const y = Number(year), m = Number(month), d = Number(day), h = Number(hour), min = Number(minute);
  const calendar = new Date(Date.UTC(y, m - 1, d));
  if (calendar.getUTCFullYear() !== y || calendar.getUTCMonth() !== m - 1 || calendar.getUTCDate() !== d || h > 23 || min > 59) return null;
  const timestamp = Date.parse(value + ":00+02:00");
  return Number.isFinite(timestamp) ? new Date(timestamp).toISOString() : null;
}

export async function createBusinessContact(fd: FormData) {
  const parsed = contactSchema.safeParse(Object.fromEntries(
    ["businessId", "fullName", "organization", "position", "email", "phone", "source", "assignedTo", "notes"]
      .map((key) => [key, String(fd.get(key) || "")]),
  ));
  if (!parsed.success) redirect("/dashboard/rede/empresa?error=input");
  const { supabase, user } = await actor();
  const value = parsed.data;
  if (!await canManageBusiness(supabase, user.id, value.businessId)) redirect("/dashboard/rede/empresa?error=access");
  const { error } = await supabase.from("business_contacts").insert({
    business_id: value.businessId, full_name: value.fullName, organization: value.organization || null,
    position: value.position || null, email: value.email || null, phone: value.phone || null,
    source: value.source || null, assigned_to: value.assignedTo || null, notes: value.notes || null, created_by: user.id,
  });
  if (error) redirect("/dashboard/rede/empresa?error=save");
  revalidatePath("/dashboard/rede/empresa");
  redirect("/dashboard/rede/empresa?saved=1");
}

export async function updateBusinessContact(fd: FormData) {
  const contactId = String(fd.get("contactId") || "");
  const parsed = contactSchema.safeParse(Object.fromEntries(
    ["businessId", "fullName", "organization", "position", "email", "phone", "source", "assignedTo", "notes"]
      .map((key) => [key, String(fd.get(key) || "")]),
  ));
  if (!z.string().uuid().safeParse(contactId).success || !parsed.success) redirect("/dashboard/rede/empresa?error=input");
  const { supabase, user } = await actor();
  const value = parsed.data;
  if (!await canManageBusiness(supabase, user.id, value.businessId)) redirect("/dashboard/rede/empresa?error=access");
  const { data: existing } = await supabase.from("business_contacts").select("id")
    .eq("id", contactId).eq("business_id", value.businessId).maybeSingle();
  if (!existing) redirect("/dashboard/rede/empresa?error=access");
  const { data, error } = await supabase.from("business_contacts").update({
    full_name: value.fullName, organization: value.organization || null, position: value.position || null,
    email: value.email || null, phone: value.phone || null, source: value.source || null,
    assigned_to: value.assignedTo || null, notes: value.notes || null,
  }).eq("id", contactId).eq("business_id", value.businessId).select("id").maybeSingle();
  if (error || !data) redirect("/dashboard/rede/empresa?error=save");
  revalidatePath("/dashboard/rede/empresa");
  redirect("/dashboard/rede/empresa?updated=1");
}

export async function updateBusinessContactStatus(fd: FormData) {
  const id = String(fd.get("contactId") || ""), status = String(fd.get("status") || "");
  if (!z.string().uuid().safeParse(id).success || !isRelationState(status)) redirect("/dashboard/rede/empresa?error=status");
  const { supabase } = await actor();
  const { error } = await supabase.rpc("transition_business_contact_status_f378", { p_contact_id: id, p_status: status });
  if (error) redirect("/dashboard/rede/empresa?error=status");
  revalidatePath("/dashboard/rede/empresa");
  redirect("/dashboard/rede/empresa?updated=1");
}

export async function addBusinessContactInteraction(fd: FormData) {
  const id = String(fd.get("contactId") || "");
  const kind = String(fd.get("interactionType") || "NOTE");
  const summary = String(fd.get("summary") || "").trim();
  const rawNextAction = String(fd.get("nextActionAt") || "").trim();
  const nextActionAt = maputoDateTime(rawNextAction);
  if (!z.string().uuid().safeParse(id).success || !["CALL", "EMAIL", "MEETING", "MESSAGE", "NOTE"].includes(kind)
    || summary.length < 1 || summary.length > 2000 || (rawNextAction && !nextActionAt)) redirect("/dashboard/rede/empresa?error=interaction");
  const { supabase, user } = await actor();
  const { data: contact } = await supabase.from("business_contacts").select("id,business_id").eq("id", id).maybeSingle();
  if (!contact || !await canManageBusiness(supabase, user.id, contact.business_id)) redirect("/dashboard/rede/empresa?error=access");
  const { error } = await supabase.from("business_contact_interactions").insert({
    contact_id: id, business_id: contact.business_id, actor_id: user.id,
    interaction_type: kind, summary, next_action_at: nextActionAt,
  });
  if (error) redirect("/dashboard/rede/empresa?error=interaction");
  revalidatePath("/dashboard/rede/empresa");
  redirect("/dashboard/rede/empresa?logged=1");
}
