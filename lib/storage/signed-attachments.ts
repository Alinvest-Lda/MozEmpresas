import type { SupabaseClient } from "@supabase/supabase-js";

const SIGNED_URL_TTL_SECONDS = 60 * 60;

/**
 * Resolve private Storage objects through their row-level access policy.
 * Public callers can sign only objects attached to published resources;
 * authenticated owners and administrators retain their scoped access.
 */
export async function createSignedStorageUrlMap(
  supabase: SupabaseClient,
  bucket: "listing-media" | "publication-media" | "repository-files",
  paths: readonly string[],
): Promise<Map<string, string>> {
  const uniquePaths = [...new Set(paths.filter((path) => typeof path === "string" && path.trim().length > 0))];
  if (uniquePaths.length === 0) return new Map();

  const storage = supabase.storage.from(bucket);
  const entries = await Promise.all(uniquePaths.map(async (path) => {
    const { data, error } = await storage.createSignedUrl(path, SIGNED_URL_TTL_SECONDS);
    return [path, error ? null : data?.signedUrl ?? null] as const;
  }));
  return new Map(entries.filter((entry): entry is readonly [string, string] => entry[1] !== null));
}
