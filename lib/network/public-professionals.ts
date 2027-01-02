import type { createClient } from "@/lib/supabase/server";

export type PublicProfessional = {
  user_id: string; full_name: string; location: string | null; headline: string | null; about: string | null;
  skills: string[]; experience_summary: string | null; business_name: string | null; business_slug: string | null;
};

/** People who chose to be found without an account. Never includes contact details. */
export async function findPublicProfessionals(
  supabase: Awaited<ReturnType<typeof createClient>>,
  filter: { query?: string; businessId?: string; userId?: string; location?: string; limit?: number },
) {
  const { data, error } = await supabase.rpc("public_professionals", {
    p_query: filter.query || null, p_business_id: filter.businessId ?? null,
    p_user_id: filter.userId ?? null, p_limit: filter.limit ?? 24, p_location: filter.location || null,
  });
  return { people: (data ?? []) as PublicProfessional[], error: Boolean(error) };
}
