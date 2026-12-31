import { NextResponse } from "next/server";
import { isUuid } from "@/lib/businesses/trust";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

/** Records who opened the document, then redirects to a link that lasts one minute. */
export async function GET(_request: Request, { params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const headers = { "Cache-Control": "no-store" };
  const unavailable = NextResponse.json({ error: "O documento não está disponível para a sua conta." }, { status: 404, headers });
  if (!isUuid(id)) return unavailable;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ error: "Inicie sessão para abrir o documento." }, { status: 401, headers });
  const { data: path, error } = await supabase.rpc("open_business_trust_document", { p_document_id: id });
  if (error || typeof path !== "string") return unavailable;
  const { data, error: signError } = await supabase.storage.from("business-trust").createSignedUrl(path, 60);
  if (signError || !data?.signedUrl) return unavailable;
  return NextResponse.redirect(data.signedUrl, { status: 303, headers });
}
