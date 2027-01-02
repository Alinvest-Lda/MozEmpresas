"use server";

import { parseSkills } from "@/lib/network/skills";
import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { requireNormalAccount } from "@/lib/auth/access";
import { savePublicationAttachments } from "@/lib/publications/attachments";
import { isValidOpportunityId, parseMaputoDate } from "@/lib/opportunities/validation";
import { canSaveOpportunityType, isPublishableOpportunityType } from "@/lib/opportunities/types";

const text = (v: FormDataEntryValue | null) => typeof v === "string" ? v.trim() : "";

async function user() {
  const context = await requireNormalAccount();
  if (!context.user) redirect("/login");
  return { supabase: context.supabase, userId: context.user.id };
}
export async function applyToOpportunity(formData: FormData) {
  const { supabase, userId } = await user();
  const opportunityId = text(formData.get("opportunity_id"));
  const businessId = text(formData.get("business_id")) || null;
  const coverNote = text(formData.get("cover_note")) || null;
  if (!isValidOpportunityId(opportunityId)) redirect("/oportunidades?application=error");

  if (coverNote && coverNote.length > 5000) redirect("/oportunidades?application=error");

  const { data: submission, error: submissionError } = await supabase.rpc("submit_opportunity_application", {
    p_opportunity_id: opportunityId,
    p_applicant_business_id: businessId,
    p_cover_note: coverNote,
  });
  if (submissionError) {
    const message = submissionError.message || "";
    if (message.includes("BUSINESS_MANAGEMENT_REQUIRED")) redirect("/oportunidades?application=forbidden");
    if (message.includes("APPLICATION_NOT_EDITABLE")) redirect("/oportunidades?application=locked");
    if (message.includes("OPPORTUNITY_NOT_OPEN")) redirect("/oportunidades?application=closed");
    redirect("/oportunidades?application=error");
  }
  const action = submission?.action === "updated" ? "updated" : "submitted";
  await supabase.from("platform_conversion_events").insert({
    user_id: userId,
    visitor_key: "user:" + userId,
    event_type: "OPPORTUNITY_APPLY",
    entity_type: "opportunity",
    entity_id: opportunityId,
    source: "opportunity_detail",
    metadata: { action },
  });
  const { data: opportunity } = await supabase
    .from("opportunities")
    .select("slug")
    .eq("id", opportunityId)
    .maybeSingle();
  if (!opportunity?.slug || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(opportunity.slug)) {
    redirect("/oportunidades?application=submitted");
  }
  redirect("/oportunidades/" + encodeURIComponent(opportunity.slug) + "?application=submitted");
}


export async function createOpportunity(formData: FormData) {
  const { supabase, userId } = await user();
  const title = text(formData.get("title"));
  const type = text(formData.get("type")).toUpperCase();
  const description = text(formData.get("description"));
  const organization = text(formData.get("organization")) || null;
  const location = text(formData.get("location")) || null;
  const requirements = text(formData.get("requirements")) || null;
  const skills = parseSkills(text(formData.get("skills")));
  const opensAt = text(formData.get("opens_at")) || null;
  const closesAt = text(formData.get("closes_at")) || null;

  const opensDate = parseMaputoDate(opensAt);
  const closesDate = parseMaputoDate(closesAt);
  const opensTime = opensDate?.getTime() ?? null;
  const closesTime = closesDate?.getTime() ?? null;
  if (
    title.length < 4 || title.length > 180 ||
    description.length < 10 || description.length > 10000 ||
    !isPublishableOpportunityType(type) ||
    (organization && organization.length > 180) ||
    (location && location.length > 180) ||
    (requirements && requirements.length > 5000) ||
    (opensAt !== null && !opensDate) ||
    (closesAt !== null && !closesDate) ||
    (opensTime !== null && !Number.isFinite(opensTime)) ||
    (closesTime !== null && !Number.isFinite(closesTime)) ||
    (closesTime !== null && opensTime !== null && closesTime < opensTime)
  ) {
    redirect("/dashboard/oportunidades?publish=error");
  }

  const base = title.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 70) || "oportunidade";
  const slug = `${base}-${crypto.randomUUID().slice(0, 8)}`;

  const { data: createdOpportunity, error } = await supabase.from("opportunities").insert({
    owner_id: userId,
    title,
    slug,
    type,
    description,
    organization,
    location,
    requirements,
    skills,
    opens_at: opensDate?.toISOString() ?? null,
    closes_at: closesDate?.toISOString() ?? null,
    status: "DRAFT",
  }).select("id").single();

  if (error) redirect("/dashboard/oportunidades?publish=error");
  try {
    await savePublicationAttachments(supabase, userId, "OPPORTUNITY", createdOpportunity?.id ?? "", formData.getAll("attachments"));
  } catch {
    // Keep the opportunity in DRAFT if any selected attachment fails.
    redirect("/dashboard/oportunidades?publish=attachments-error");
  }

  const { error: publishError } = await supabase.rpc("owner_change_opportunity_status_f373", {
    p_opportunity_id: createdOpportunity.id,
    p_new_status: "PUBLISHED",
  });
  if (publishError) redirect(publishError.message?.includes("OPPORTUNITY_OUTSIDE_PUBLICATION_WINDOW")
    ? "/dashboard/oportunidades?publish=deadline"
    : "/dashboard/oportunidades?publish=error");

  revalidatePath("/dashboard/oportunidades");
  revalidatePath("/oportunidades");
  redirect("/dashboard/oportunidades?publish=success");
}

export async function updateOpportunity(formData: FormData) {
  const { supabase, userId } = await user();
  const opportunityId = text(formData.get("opportunity_id"));
  const title = text(formData.get("title"));
  const type = text(formData.get("type")).toUpperCase();
  const description = text(formData.get("description"));
  const organization = text(formData.get("organization")) || null;
  const location = text(formData.get("location")) || null;
  const requirements = text(formData.get("requirements")) || null;
  const skills = parseSkills(text(formData.get("skills")));
  const opensDate = parseMaputoDate(text(formData.get("opens_at")) || null);
  const closesDate = parseMaputoDate(text(formData.get("closes_at")) || null);

  if (!isValidOpportunityId(opportunityId)
    || title.length < 4 || title.length > 180
    || description.length < 10 || description.length > 10000
    || (organization && organization.length > 180)
    || (location && location.length > 180)
    || (requirements && requirements.length > 5000)
    || (text(formData.get("opens_at")) && !opensDate)
    || (text(formData.get("closes_at")) && !closesDate)
    || (opensDate && closesDate && closesDate.getTime() < opensDate.getTime())) {
    redirect("/dashboard/oportunidades?edit=error");
  }

  const { data: existing, error: lookupError } = await supabase
    .from("opportunities")
    .select("id,slug,status,type")
    .eq("id", opportunityId)
    .eq("owner_id", userId)
    .is("partner_account_id", null)
    .neq("status", "ARCHIVED")
    .maybeSingle();
  if (lookupError || !existing) redirect("/dashboard/oportunidades?status=forbidden");
  if (!canSaveOpportunityType(type, existing.type)) redirect("/dashboard/oportunidades?edit=error");

  const { data: updated, error } = await supabase.from("opportunities").update({
    title, type, description, organization, location, requirements, skills,
    opens_at: opensDate?.toISOString() ?? null,
    closes_at: closesDate?.toISOString() ?? null,
    updated_at: new Date().toISOString(),
  }).eq("id", opportunityId).eq("owner_id", userId).is("partner_account_id", null).neq("status", "ARCHIVED").select("id").maybeSingle();
  if (error || !updated) redirect("/dashboard/oportunidades?edit=error");

  try {
    await savePublicationAttachments(supabase, userId, "OPPORTUNITY", opportunityId, formData.getAll("attachments"));
  } catch {
    redirect("/dashboard/oportunidades?edit=attachments-error");
  }

  revalidatePath("/dashboard/oportunidades");
  revalidatePath("/oportunidades");
  revalidatePath("/oportunidades/" + existing.slug);
  redirect("/dashboard/oportunidades?edit=updated");
}

export async function completeDraftOpportunity(formData: FormData) {
  const { supabase, userId } = await user();
  const opportunityId = text(formData.get("opportunity_id"));
  if (!isValidOpportunityId(opportunityId)) redirect("/dashboard/oportunidades?publish=error");

  const { data: draft, error: lookupError } = await supabase
    .from("opportunities")
    .select("id")
    .eq("id", opportunityId)
    .eq("owner_id", userId)
    .is("partner_account_id", null)
    .eq("status", "DRAFT")
    .maybeSingle();
  if (lookupError || !draft) redirect("/dashboard/oportunidades?status=forbidden");

  try {
    await savePublicationAttachments(supabase, userId, "OPPORTUNITY", opportunityId, formData.getAll("attachments"));
  } catch {
    redirect("/dashboard/oportunidades?publish=attachments-error");
  }

  const { error } = await supabase.rpc("owner_change_opportunity_status_f373", {
    p_opportunity_id: opportunityId,
    p_new_status: "PUBLISHED",
  });
  if (error) redirect(error.message?.includes("OPPORTUNITY_OUTSIDE_PUBLICATION_WINDOW")
    ? "/dashboard/oportunidades?publish=deadline"
    : "/dashboard/oportunidades?publish=error");

  revalidatePath("/dashboard/oportunidades");
  revalidatePath("/oportunidades");
  redirect("/dashboard/oportunidades?publish=success");
}

export async function updateOpportunityStatus(formData: FormData) {
  const { supabase } = await user();
  const opportunityId = text(formData.get("opportunity_id"));
  const status = text(formData.get("status")).toUpperCase();
  if (!isValidOpportunityId(opportunityId) || !["PUBLISHED", "CLOSED", "ARCHIVED"].includes(status)) {
    redirect("/dashboard/oportunidades?status=error");
  }

  const { error } = await supabase.rpc("owner_change_opportunity_status_f373", {
    p_opportunity_id: opportunityId,
    p_new_status: status,
  });
  if (error) {
    const message = error.message || "";
    if (message.includes("OPPORTUNITY_NOT_FOUND") || message.includes("OPPORTUNITY_FORBIDDEN")) {
      redirect("/dashboard/oportunidades?status=forbidden");
    }
    if (message.includes("INVALID_OPPORTUNITY_STATUS_TRANSITION")) {
      redirect("/dashboard/oportunidades?status=invalid-transition");
    }
    if (message.includes("OPPORTUNITY_OUTSIDE_PUBLICATION_WINDOW")) {
      redirect("/dashboard/oportunidades?status=deadline");
    }
    if (message.includes("OPPORTUNITY_STATUS_UNCHANGED")) {
      redirect("/dashboard/oportunidades?status=unchanged");
    }
    redirect("/dashboard/oportunidades?status=error");
  }

  revalidatePath("/dashboard/oportunidades");
  revalidatePath("/oportunidades");
  redirect("/dashboard/oportunidades?status=updated");
}

export async function decideApplication(formData: FormData) {
  const { supabase } = await user();
  const opportunityId = text(formData.get("opportunity_id"));
  const applicationId = text(formData.get("application_id"));
  const status = text(formData.get("status")).toUpperCase();
  const note = text(formData.get("note"));
  if (!isValidOpportunityId(opportunityId)) redirect("/dashboard/oportunidades");
  const page = "/dashboard/oportunidades/" + opportunityId + "/candidaturas";
  if (!isValidOpportunityId(applicationId) || note.length > 1000) redirect(page + "?result=error");
  const { error } = await supabase.rpc("decide_opportunity_application", {
    p_application_id: applicationId, p_new_status: status, p_note: note || null,
  });
  if (error) {
    const code = error.message.includes("REJECTION_NOTE_REQUIRED") ? "note"
      : /TRANSITION|UNCHANGED/.test(error.message) ? "stale" : "error";
    redirect(page + "?result=" + code);
  }
  revalidatePath(page);
  redirect(page + "?result=success");
}

export async function withdrawApplication(formData: FormData) {
  const { supabase } = await user();
  const applicationId = text(formData.get("application_id"));
  if (!isValidOpportunityId(applicationId)) redirect("/dashboard/candidaturas?result=error");
  const { error } = await supabase.rpc("withdraw_opportunity_application", { p_application_id: applicationId });
  if (error) redirect("/dashboard/candidaturas?result=" + (/TRANSITION|UNCHANGED/.test(error.message) ? "stale" : "error"));
  revalidatePath("/dashboard/candidaturas");
  redirect("/dashboard/candidaturas?result=withdrawn");
}
