"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { getPlatformPermissionContext } from "@/lib/auth/platform-permissions";
import { repositoryTypeLabels } from "@/lib/repository/types";

const page = "/dashboard/admin/repositorio";

function refresh() {
  revalidatePath(page);
  revalidatePath("/repositorio", "layout");
}

export async function saveRepositoryItem(formData: FormData): Promise<void> {
  const parsed = z.object({
    id: z.string().uuid().nullable(),
    title: z.string().trim().min(3).max(180),
    description: z.string().trim().max(8000),
    type: z.string().refine((value) => Object.hasOwn(repositoryTypeLabels, value)),
    isPublic: z.enum(["true", "false"]),
    reason: z.string().trim().min(8).max(500),
  }).safeParse({
    id: formData.get("id") || null, title: formData.get("title"), description: formData.get("description") ?? "",
    type: formData.get("type"), isPublic: formData.get("is_public"), reason: formData.get("reason"),
  });
  if (!parsed.success) redirect(page + "?result=invalid");
  const { supabase, authorized } = await getPlatformPermissionContext("content.manage");
  if (!authorized) redirect("/dashboard/admin");
  const { id, title, description, type, isPublic, reason } = parsed.data;
  const { error } = await supabase.rpc("admin_save_repository_item", {
    p_id: id, p_title: title, p_description: description, p_item_type: type, p_is_public: isPublic === "true", p_reason: reason,
  });
  if (error) redirect(page + "?result=error");
  refresh();
  redirect(page + "?result=success");
}

/** Called after the browser has uploaded the file straight to private storage. */
export async function attachRepositoryFile(itemId: string, storagePath: string, fileName: string): Promise<{ error?: string }> {
  const { supabase, authorized } = await getPlatformPermissionContext("content.manage");
  if (!authorized) return { error: "Sem autorização para gerir o repositório." };
  if (!z.string().uuid().safeParse(itemId).success || !storagePath.startsWith(itemId + "/")) return { error: "Ficheiro inválido." };
  const { error } = await supabase.rpc("admin_attach_repository_file", { p_item_id: itemId, p_storage_path: storagePath, p_file_name: fileName });
  if (error) {
    await supabase.storage.from("repository-files").remove([storagePath]);
    return { error: "O ficheiro não foi associado ao recurso. Tente novamente." };
  }
  refresh();
  return {};
}

export async function removeRepositoryFile(formData: FormData): Promise<void> {
  const fileId = String(formData.get("file_id") ?? "");
  if (!z.string().uuid().safeParse(fileId).success) redirect(page + "?result=invalid");
  const { supabase, authorized } = await getPlatformPermissionContext("content.manage");
  if (!authorized) redirect("/dashboard/admin");
  const { data: path, error } = await supabase.rpc("admin_detach_repository_file", { p_file_id: fileId });
  if (error || typeof path !== "string") redirect(page + "?result=error");
  // The file is already unlinked and unreadable by the public if this cleanup fails.
  await supabase.storage.from("repository-files").remove([path]);
  refresh();
  redirect(page + "?result=removed");
}
