"use server";

import { parseSkills } from "@/lib/network/skills";
import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { requireNormalAccount } from "@/lib/auth/access";
import { canManageBusiness } from "@/lib/businesses/permissions";
import { canTransitionCommerceOrder, canTransitionCommercePayment, canTransitionCommerceFulfillment, commerceOrderTransitions } from "@/lib/commerce/state-machine";
import { MARKETPLACE_ATTACHMENT_TYPES, validateAttachmentContentSelection, validateAttachmentSelection } from "@/lib/publications/attachment-validation";

function text(value: FormDataEntryValue | null) {
  return typeof value === "string" ? value.trim() : "";
}

function number(value: FormDataEntryValue | null, fallback = 0) {
  const parsed = Number(text(value).replace(",", "."));
  return Number.isFinite(parsed) ? parsed : fallback;
}

async function currentUser() {
  const context = await requireNormalAccount();
  if (!context.user) redirect("/login?next=/dashboard/marketplace");
  return { supabase: context.supabase, userId: context.user.id };
}
export async function createListing(formData: FormData) {
  const { supabase, userId } = await currentUser();
  const title = text(formData.get("title"));
  const description = text(formData.get("description"));
  const type = text(formData.get("type")).toUpperCase();
  const businessId = text(formData.get("business_id"));
  const categoryId = text(formData.get("category_id")) || null;
  const location = text(formData.get("location")) || null;
  const skills = parseSkills(text(formData.get("skills")));
  const priceRaw = text(formData.get("price"));
  const price = priceRaw ? number(priceRaw, NaN) : null;

  if (!title || title.length > 180 || !description || description.length > 8000 || !businessId || !["PRODUCT", "SERVICE"].includes(type)) {
    redirect("/dashboard/marketplace?publish=error");
  }
  if (price !== null && (!Number.isFinite(price) || price < 0)) {
    redirect("/dashboard/marketplace?publish=error");
  }
  if (!(await canManageBusiness(supabase, userId, businessId))) {
    redirect("/dashboard/marketplace?publish=forbidden");
  }

  const base = title.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 70) || "oferta";
  const slug = `${base}-${crypto.randomUUID().slice(0, 8)}`;

  const attachmentValidation = validateAttachmentSelection(formData.getAll("attachments"), {
    maxFiles: 10,
    maxBytesPerFile: 10 * 1024 * 1024,
    allowedMimeTypes: MARKETPLACE_ATTACHMENT_TYPES,
  });
  if (!attachmentValidation.files) redirect("/dashboard/marketplace?publish=error");
  const attachments = attachmentValidation.files;
  if (!(await validateAttachmentContentSelection(attachments))) redirect("/dashboard/marketplace?publish=error");

  const { data: createdListing, error } = await supabase.from("listings").insert({
    owner_id: userId,
    business_id: businessId,
    title,
    slug,
    description,
    type,
    price,
    currency: "MZN",
    status: "DRAFT",
    category_id: categoryId,
    location,
    skills,
  }).select("id").single();

  if (error || !createdListing) redirect("/dashboard/marketplace?publish=error");
  const listingIdPlaceholder = createdListing.id;
  const uploadedStoragePaths: string[] = [];

  async function cleanupDraftListing(): Promise<boolean> {
    // Remove relational metadata before deleting the draft so no attachment row
    // can survive while pointing to an object that has already been removed.
    const { error: metadataCleanupError } = await supabase
      .from("listing_attachments")
      .delete()
      .eq("listing_id", listingIdPlaceholder);
    if (metadataCleanupError) return false;

    let storageCleanupFailed = false;
    if (uploadedStoragePaths.length) {
      const { error: storageCleanupError } = await supabase.storage.from("listing-media").remove(uploadedStoragePaths);
      storageCleanupFailed = Boolean(storageCleanupError);
    }

    const { error: listingCleanupError } = await supabase
      .from("listings")
      .delete()
      .eq("id", listingIdPlaceholder)
      .eq("status", "DRAFT");
    return !storageCleanupFailed && !listingCleanupError;
  }

  for (const file of attachments) {
    const kind = file.type.startsWith("image/") ? "IMAGE" : "DOCUMENT";
    const safeName = file.name.toLowerCase().replace(/[^a-z0-9._-]+/g, "-").slice(-120);
    const storagePath = `${userId}/${listingIdPlaceholder}/${crypto.randomUUID()}-${safeName}`;
    // Track the attempted path before upload so an ambiguous upload failure can also be cleaned up.
    uploadedStoragePaths.push(storagePath);
    const { error: uploadError } = await supabase.storage.from("listing-media").upload(storagePath, file, { contentType: file.type, upsert: false });
    if (uploadError) {
      const cleaned = await cleanupDraftListing();
      redirect(cleaned ? "/dashboard/marketplace?publish=error" : "/dashboard/marketplace?publish=cleanup-error");
    }
    const { error: attachmentError } = await supabase.from("listing_attachments").insert({ listing_id: listingIdPlaceholder, storage_path: storagePath, file_name: file.name, mime_type: file.type, size_bytes: file.size, kind });
    if (attachmentError) {
      const cleaned = await cleanupDraftListing();
      redirect(cleaned ? "/dashboard/marketplace?publish=error" : "/dashboard/marketplace?publish=cleanup-error");
    }
  }

  const { error: publishError } = await supabase.rpc("owner_change_listing_status_f375", {
    p_listing_id: listingIdPlaceholder,
    p_new_status: "PUBLISHED",
  });
  if (publishError) {
    const cleaned = await cleanupDraftListing();
    redirect(cleaned ? "/dashboard/marketplace?publish=error" : "/dashboard/marketplace?publish=cleanup-error");
  }

  redirect("/dashboard/marketplace?publish=success");
}

export async function createOrder(formData: FormData) {
  const { supabase, userId } = await currentUser();
  const listingId = text(formData.get("listing_id"));
  const buyerBusinessId = text(formData.get("buyer_business_id")) || null;
  const quantityRaw = text(formData.get("quantity"));
  const quantity = quantityRaw ? number(quantityRaw, NaN) : 1;
  const notes = text(formData.get("notes")) || null;

  if (!listingId || !Number.isFinite(quantity) || quantity <= 0 || quantity > 1_000_000 || (notes && notes.length > 2000)) {
    redirect("/dashboard/marketplace?request=error");
  }

  const { data: listing } = await supabase
    .from("listings")
    .select("id,title,type,price,currency,business_id,owner_id,status")
    .eq("id", listingId)
    .eq("status", "PUBLISHED")
    .maybeSingle();

  if (!listing || listing.owner_id === userId) redirect("/dashboard/marketplace?request=error");
  if (buyerBusinessId && !(await canManageBusiness(supabase, userId, buyerBusinessId))) redirect("/dashboard/marketplace?request=forbidden");

  const { data: orderId, error: orderError } = await supabase.rpc("create_commerce_order", {
    p_listing_id: listing.id,
    p_buyer_business_id: buyerBusinessId,
    p_quantity: quantity,
    p_notes: notes,
  });
  if (orderError || !orderId) redirect("/dashboard/marketplace?request=error");
  await supabase.from("platform_conversion_events").insert({
    user_id: userId,
    visitor_key: "user:" + userId,
    event_type: "CONTACT_CLICK",
    entity_type: "listing",
    entity_id: listing.id,
    source: "commerce_order",
    metadata: { action: "contact_request", order_id: String(orderId) },
  });
  redirect("/dashboard/marketplace?request=" + orderId);
}

export async function updateOrderStatus(formData: FormData) {
  const { supabase, userId } = await currentUser();
  const orderId = text(formData.get("order_id"));
  const status = text(formData.get("status")).toUpperCase();
  if (!orderId || !Object.values(commerceOrderTransitions).flat().includes(status)) redirect("/dashboard/marketplace?status=error");

  const { data: items } = await supabase.from("commerce_order_items").select("seller_business_id").eq("order_id", orderId);
  const sellerIds = [...new Set((items ?? []).map(item => item.seller_business_id).filter(Boolean))];
  let authorized = false;
  for (const businessId of sellerIds) if (await canManageBusiness(supabase, userId, businessId)) { authorized = true; break; }
  if (!authorized) redirect("/dashboard/marketplace?status=forbidden");

  const { data: result, error } = await supabase.rpc("transition_commerce_order", {
    p_order_id: orderId,
    p_new_status: status,
    p_note: "Estado actualizado pela empresa vendedora. Qualquer negociação ou pagamento decorre fora do MozEmpresas.",
  });
  if (error) {
    const code = error.message ?? "";
    redirect(code.includes("ORDER_REFUND_REQUIRED_BEFORE_CANCELLATION") || code.includes("ORDER_FULFILMENT_ALREADY_STARTED")
      ? "/dashboard/marketplace?status=invalid-cancellation"
      : code.includes("INVALID_TRANSITION") || code.includes("ORDER_ALREADY_CHANGED")
        ? "/dashboard/marketplace?status=invalid-transition"
        : code.includes("ORDER_FORBIDDEN") ? "/dashboard/marketplace?status=forbidden"
        : "/dashboard/marketplace?status=error");
  }
  if (!result) redirect("/dashboard/marketplace?status=error");
  revalidatePath("/dashboard/marketplace");
  redirect("/dashboard/marketplace?status=updated");
}

export async function cancelOrder(formData: FormData) {
  const { supabase, userId } = await currentUser();
  const orderId = text(formData.get("order_id"));
  if (!orderId) redirect("/dashboard/marketplace?status=error");

  const { data: result, error } = await supabase.rpc("transition_commerce_order", {
    p_order_id: orderId,
    p_new_status: "CANCELLED",
    p_note: "Interesse comercial cancelado pelo utilizador.",
  });
  if (error) {
    const code = error.message ?? "";
    redirect(code.includes("INVALID_TRANSITION") || code.includes("ORDER_ALREADY_CHANGED")
      ? "/dashboard/marketplace?status=invalid-transition"
      : code.includes("ORDER_FORBIDDEN") ? "/dashboard/marketplace?status=forbidden"
      : "/dashboard/marketplace?status=error");
  }
  if (!result) redirect("/dashboard/marketplace?status=error");
  revalidatePath("/dashboard/marketplace");
  redirect("/dashboard/marketplace?status=cancelled");
}


export async function updateOrderProgress(formData: FormData) {
  const { supabase, userId } = await currentUser();
  const orderId = text(formData.get("order_id"));
  const paymentStatus = text(formData.get("payment_status")).toUpperCase();
  const fulfillmentStatus = text(formData.get("fulfillment_status")).toUpperCase();
  const paymentReference = text(formData.get("payment_reference")) || null;
  const allowedPayments = ["NOT_REQUIRED","PENDING","PROOF_SUBMITTED","PAID","FAILED","REFUNDED"];
  const allowedFulfillment = ["NOT_STARTED","IN_PROGRESS","DELIVERED","COMPLETED","CANCELLED"];
  if (!orderId || !allowedPayments.includes(paymentStatus) || !allowedFulfillment.includes(fulfillmentStatus)
    || (paymentReference && paymentReference.length > 200)) redirect("/dashboard/marketplace?status=error");

  const { data: items } = await supabase.from("commerce_order_items").select("seller_business_id").eq("order_id", orderId);
  const sellerIds = [...new Set((items ?? []).map(item => item.seller_business_id).filter(Boolean))];
  let authorized = false;
  for (const businessId of sellerIds) if (await canManageBusiness(supabase, userId, businessId)) { authorized = true; break; }
  if (!authorized) redirect("/dashboard/marketplace?status=forbidden");

  const { data: current, error: currentError } = await supabase.from("commerce_orders")
    .select("status,payment_status,fulfillment_status,payment_reference").eq("id", orderId).maybeSingle();
  if (currentError || !current) redirect("/dashboard/marketplace?status=error");
  const currentPayment = current.payment_status || "NOT_REQUIRED";
  const currentFulfillment = current.fulfillment_status || "NOT_STARTED";
  if (!canTransitionCommercePayment(currentPayment, paymentStatus)
    || !canTransitionCommerceFulfillment(currentFulfillment, fulfillmentStatus)) {
    redirect("/dashboard/marketplace?status=invalid-progress");
  }
  if (current.status === "CANCELLED") {
    if (currentPayment !== "PAID" || paymentStatus !== "REFUNDED" || fulfillmentStatus !== currentFulfillment) {
      redirect("/dashboard/marketplace?status=invalid-progress");
    }
  } else if (current.status !== "AGREED" && current.status !== "COMPLETED") {
    redirect("/dashboard/marketplace?status=progress-after-agreement");
  }

  const { error } = await supabase.rpc("update_commerce_order_progress", {
    p_order_id: orderId,
    p_payment_status: paymentStatus,
    p_fulfillment_status: fulfillmentStatus,
    p_payment_reference: paymentReference,
  });
  if (error) redirect(error.message.includes("INVALID_COMMERCE_PAYMENT_TRANSITION") || error.message.includes("INVALID_COMMERCE_FULFILLMENT_TRANSITION") || error.message.includes("COMMERCE_ORDER_PROGRESS_REQUIRES_AGREEMENT") || error.message.includes("ORDER_REFUND_REQUIRED_BEFORE_CANCELLATION") || error.message.includes("COMMERCE_ORDER_CANCELLED_PROGRESS_LOCKED") ? "/dashboard/marketplace?status=invalid-progress" : "/dashboard/marketplace?status=error");
  revalidatePath("/dashboard/marketplace");
  redirect("/dashboard/marketplace?status=updated");
}

export async function updateListing(_state: { error?: string; success?: string }, formData: FormData): Promise<{ error?: string; success?: string }> {
  const { supabase, userId } = await currentUser();
  const listingId = text(formData.get("listing_id"));
  const title = text(formData.get("title"));
  const description = text(formData.get("description"));
  const type = text(formData.get("type")).toUpperCase();
  const businessId = text(formData.get("business_id"));
  const categoryId = text(formData.get("category_id")) || null;
  const location = text(formData.get("location")) || null;
  const skills = parseSkills(text(formData.get("skills")));
  const priceRaw = text(formData.get("price"));
  const price = priceRaw ? number(priceRaw, NaN) : null;

  if (!listingId || !title || title.length > 180 || !description || description.length > 8000 || !businessId || !["PRODUCT","SERVICE"].includes(type)) {
    redirect("/dashboard/marketplace?status=error");
  }
  if (price !== null && (!Number.isFinite(price) || price < 0)) {
    redirect("/dashboard/marketplace?status=error");
  }
  if (!(await canManageBusiness(supabase, userId, businessId))) {
    redirect("/dashboard/marketplace?status=forbidden");
  }

  const { data: existing, error: existingError } = await supabase
    .from("listings")
    .select("id,owner_id,business_id,status")
    .eq("id", listingId)
    .maybeSingle();

  if (existingError || !existing) redirect("/dashboard/marketplace?status=forbidden");
  if (existing.status === "ARCHIVED") redirect("/dashboard/marketplace?status=invalid-transition");
  // Require access to the listing's current business, not merely the destination
  // business supplied in the form. Legacy listings without a business are editable
  // only by their recorded owner.
  if (existing.business_id) {
    if (!(await canManageBusiness(supabase, userId, existing.business_id))) {
      redirect("/dashboard/marketplace?status=forbidden");
    }
  } else if (existing.owner_id !== userId) {
    redirect("/dashboard/marketplace?status=forbidden");
  }

  const attachments = formData.getAll("attachments").filter((value): value is File => value instanceof File && value.size > 0);
  if (attachments.length > 10) redirect("/dashboard/marketplace/" + listingId + "?status=attachments-error");
  const allowed = new Set(["image/jpeg","image/png","image/webp","application/pdf","application/msword","application/vnd.openxmlformats-officedocument.wordprocessingml.document","application/vnd.ms-excel","application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"]);
  if (attachments.some((file) => !allowed.has(file.type) || file.size > 10 * 1024 * 1024) || !(await validateAttachmentContentSelection(attachments))) redirect("/dashboard/marketplace/" + listingId + "?status=attachments-error");

  const base = title.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 70) || "oferta";
  const slug = `${base}-${crypto.randomUUID().slice(0, 8)}`;

  const uploadedStoragePaths: string[] = [];
  async function cleanupNewAttachments(): Promise<boolean> {
    if (!uploadedStoragePaths.length) return true;
    const { error: metadataError } = await supabase
      .from("listing_attachments")
      .delete()
      .eq("listing_id", listingId)
      .in("storage_path", uploadedStoragePaths);
    if (metadataError) return false;
    const { error: storageError } = await supabase.storage.from("listing-media").remove(uploadedStoragePaths);
    return !storageError;
  }

  for (const file of attachments) {
    const kind = file.type.startsWith("image/") ? "IMAGE" : "DOCUMENT";
    const safeName = file.name.toLowerCase().replace(/[^a-z0-9._-]+/g, "-").slice(-120);
    const storagePath = `${userId}/${listingId}/${crypto.randomUUID()}-${safeName}`;
    // Track the attempted path before upload so an ambiguous upload failure can also be cleaned up.
    uploadedStoragePaths.push(storagePath);
    const { error: uploadError } = await supabase.storage.from("listing-media").upload(storagePath, file, { contentType: file.type, upsert: false });
    if (uploadError) {
      await cleanupNewAttachments();
      redirect("/dashboard/marketplace/" + listingId + "?status=attachments-error");
    }
    const { error: attachmentError } = await supabase.from("listing_attachments").insert({ listing_id: listingId, storage_path: storagePath, file_name: file.name, mime_type: file.type, size_bytes: file.size, kind });
    if (attachmentError) {
      await cleanupNewAttachments();
      redirect("/dashboard/marketplace/" + listingId + "?status=attachments-error");
    }
  }

  const { data: updatedListing, error: listingUpdateError } = await supabase.from("listings").update({
    title, description, type, business_id: businessId, category_id: categoryId, location, skills, price, currency: "MZN", slug,
    updated_at: new Date().toISOString(),
  }).eq("id", listingId).eq("status", existing.status).select("id").maybeSingle();

  if (listingUpdateError || !updatedListing) {
    const cleaned = await cleanupNewAttachments();
    redirect(cleaned ? "/dashboard/marketplace?status=error" : "/dashboard/marketplace/" + listingId + "?status=attachments-error");
  }

  revalidatePath("/dashboard/marketplace");
  revalidatePath("/dashboard/marketplace/" + listingId);
  revalidatePath("/marketplace/" + listingId);
  redirect("/dashboard/marketplace?status=updated");
  return { success: "Oferta actualizada." };
}

export async function updateListingStatus(formData: FormData) {
  const { supabase } = await currentUser();
  const listingId = text(formData.get("listing_id"));
  const status = text(formData.get("status")).toUpperCase();
  if (!listingId || !["DRAFT","PUBLISHED","PAUSED","SOLD_OUT","ARCHIVED"].includes(status)) {
    redirect("/dashboard/marketplace?status=error");
  }

  const { error } = await supabase.rpc("owner_change_listing_status_f375", {
    p_listing_id: listingId,
    p_new_status: status,
  });
  if (error) {
    const message = error.message || "";
    redirect(message.includes("INVALID_LISTING_STATUS_TRANSITION") || message.includes("LISTING_STATUS_UNCHANGED")
      ? "/dashboard/marketplace?status=invalid-transition"
      : message.includes("LISTING_FORBIDDEN") ? "/dashboard/marketplace?status=forbidden"
      : "/dashboard/marketplace?status=error");
  }

  revalidatePath("/dashboard/marketplace");
  revalidatePath("/dashboard/marketplace/" + listingId);
  revalidatePath("/marketplace/" + listingId);
  redirect("/dashboard/marketplace?status=updated");
}

export async function deleteListingAttachment(formData: FormData) {
  const { supabase, userId } = await currentUser();
  const attachmentId = text(formData.get("attachment_id"));
  if (!attachmentId) redirect("/dashboard/marketplace?status=error");

  const { data: attachment } = await supabase
    .from("listing_attachments")
    .select("id,listing_id,storage_path,mime_type")
    .eq("id", attachmentId)
    .maybeSingle();
  if (!attachment) redirect("/dashboard/marketplace?status=error");

  const { data: listing } = await supabase
    .from("listings")
    .select("id,owner_id,business_id,status")
    .eq("id", attachment.listing_id)
    .maybeSingle();
  const managesListing = listing?.business_id
    ? await canManageBusiness(supabase, userId, listing.business_id)
    : listing?.owner_id === userId;
  if (!listing || listing.status === "ARCHIVED" || !managesListing) {
    redirect("/dashboard/marketplace?status=forbidden");
  }

  // Keep a recoverable copy until the metadata row is safely removed. If the
  // database delete fails after Storage removal, restore the object so the
  // visible attachment record never points at a missing file.
  const { data: backup, error: backupError } = await supabase.storage
    .from("listing-media").download(attachment.storage_path);
  if (backupError || !backup) {
    redirect("/dashboard/marketplace/" + attachment.listing_id + "?status=attachments-error");
  }

  const { error: storageError } = await supabase.storage.from("listing-media").remove([attachment.storage_path]);
  if (storageError) redirect("/dashboard/marketplace/" + attachment.listing_id + "?status=attachments-error");

  const { data: deletedAttachment, error } = await supabase.from("listing_attachments").delete().eq("id", attachmentId).select("id").maybeSingle();
  if (error || !deletedAttachment) {
    const { error: restoreError } = await supabase.storage.from("listing-media").upload(
      attachment.storage_path, backup, { contentType: attachment.mime_type || "application/octet-stream" },
    );
    redirect(restoreError
      ? "/dashboard/marketplace/" + attachment.listing_id + "?status=attachment-recovery-error"
      : "/dashboard/marketplace/" + attachment.listing_id + "?status=attachments-error");
  }

  revalidatePath("/dashboard/marketplace/" + attachment.listing_id);
  revalidatePath("/marketplace/" + attachment.listing_id);
  redirect("/dashboard/marketplace/" + attachment.listing_id + "?status=attachment-deleted");
}

export async function deleteListing(formData: FormData) {
  const { supabase } = await currentUser();
  const listingId = text(formData.get("listing_id"));
  if (!listingId) redirect("/dashboard/marketplace?status=error");

  // Preserve the listing, its attachments and moderation history. Removal from
  // active marketplace inventory is represented by the terminal ARCHIVED state.
  const { error } = await supabase.rpc("owner_change_listing_status_f375", {
    p_listing_id: listingId,
    p_new_status: "ARCHIVED",
  });
  if (error) {
    const message = error.message || "";
    redirect(message.includes("INVALID_LISTING_STATUS_TRANSITION") || message.includes("LISTING_STATUS_UNCHANGED")
      ? "/dashboard/marketplace?status=invalid-transition"
      : message.includes("LISTING_FORBIDDEN") ? "/dashboard/marketplace?status=forbidden"
      : "/dashboard/marketplace?status=error");
  }

  revalidatePath("/dashboard/marketplace");
  revalidatePath("/dashboard/marketplace/" + listingId);
  revalidatePath("/marketplace/" + listingId);
  redirect("/dashboard/marketplace?status=updated");
}


export async function saveBuyerInterest(formData: FormData) {
  const { supabase, userId } = await currentUser();
  const businessId = text(formData.get("business_id"));
  const categoryId = text(formData.get("category_id")) || null;
  const location = text(formData.get("interest_location")) || null;
  const listingType = text(formData.get("listing_type")) || null;
  if (!businessId || (!categoryId && !location && !listingType)) return;
  if (!(await canManageBusiness(supabase, userId, businessId))) return;
  await supabase.from("business_buyer_interests").upsert({ business_id: businessId, category_id: categoryId, location, listing_type: listingType }, { onConflict: "business_id,category_id,location,listing_type" });
  revalidatePath("/dashboard/marketplace");
}

export async function removeBuyerInterest(formData: FormData) {
  const { supabase, userId } = await currentUser();
  const id = text(formData.get("id"));
  if (!id) return;
  const { data: interest } = await supabase.from("business_buyer_interests").select("id,business_id").eq("id", id).maybeSingle();
  if (!interest || !(await canManageBusiness(supabase, userId, interest.business_id))) return;
  await supabase.from("business_buyer_interests").delete().eq("id", id);
  revalidatePath("/dashboard/marketplace");
}
