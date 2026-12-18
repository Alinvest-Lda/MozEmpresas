import { NextResponse } from "next/server";
import { randomUUID } from "crypto";
import { createClient } from "@/lib/supabase/server";
import { createServiceRoleClient } from "@/lib/supabase/service-role";

export const runtime = "nodejs";
const MAX_BYTES = 10 * 1024 * 1024;
const TYPES = {
  "application/pdf": { extension: "pdf", signature: (b: Uint8Array) => b.length >= 5 && String.fromCharCode(...b.slice(0, 5)) === "%PDF-" },
  "image/jpeg": { extension: "jpg", signature: (b: Uint8Array) => b.length >= 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff },
  "image/png": { extension: "png", signature: (b: Uint8Array) => b.length >= 8 && [137,80,78,71,13,10,26,10].every((v,i) => b[i] === v) },
} as const;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export async function POST(request: Request) {
  const origin = request.headers.get("origin");
  if (!origin || origin !== new URL(request.url).origin) {
    return NextResponse.json({ error: "Origem do pedido não autorizada." }, { status: 403 });
  }
  const contentLength = Number(request.headers.get("content-length") || 0);
  if (contentLength > MAX_BYTES + 256 * 1024) {
    return NextResponse.json({ error: "O ficheiro deve ter até 10 MB." }, { status: 413 });
  }
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ error: "Sessão expirada. Inicie sessão novamente." }, { status: 401 });

  let form: FormData;
  try { form = await request.formData(); }
  catch { return NextResponse.json({ error: "Pedido de envio inválido." }, { status: 400 }); }

  const orderId = String(form.get("order_id") || "");
  const file = form.get("proof");
  if (!UUID.test(orderId) || !(file instanceof File)) {
    return NextResponse.json({ error: "Seleccione um comprovativo válido." }, { status: 400 });
  }
  if (file.size < 1 || file.size > MAX_BYTES) {
    return NextResponse.json({ error: "O ficheiro deve ter até 10 MB." }, { status: 413 });
  }
  const type = TYPES[file.type as keyof typeof TYPES];
  if (!type) return NextResponse.json({ error: "Formato não permitido. Use PDF, JPG ou PNG." }, { status: 415 });

  const { data: order, error: orderError } = await supabase
    .from("partner_ad_payment_orders")
    .select("id,account_id,payment_method,status,proof_path")
    .eq("id", orderId)
    .maybeSingle();
  if (orderError) return NextResponse.json({ error: "Não foi possível validar a ordem de pagamento." }, { status: 500 });
  if (!order) return NextResponse.json({ error: "Ordem de pagamento não encontrada ou sem acesso." }, { status: 404 });
  if (order.payment_method !== "BANK_TRANSFER" || order.status !== "PENDING") {
    return NextResponse.json({ error: "Esta ordem não aceita comprovativos neste estado." }, { status: 409 });
  }
  if (order.proof_path) return NextResponse.json({ error: "Já existe um comprovativo submetido para esta ordem." }, { status: 409 });

  const bytes = new Uint8Array(await file.arrayBuffer());
  if (!type.signature(bytes)) return NextResponse.json({ error: "O conteúdo do ficheiro não corresponde ao formato declarado." }, { status: 415 });

  let admin;
  try { admin = createServiceRoleClient(); }
  catch { return NextResponse.json({ error: "O envio seguro não está configurado no servidor." }, { status: 503 }); }

  const path = user.id + "/" + order.id + "/" + randomUUID() + "." + type.extension;
  const { error: uploadError } = await admin.storage.from("partner-payment-proofs").upload(path, bytes, {
    contentType: file.type,
    cacheControl: "0",
    upsert: false,
  });
  if (uploadError) return NextResponse.json({ error: "Não foi possível guardar o comprovativo. Tente novamente." }, { status: 503 });

  const { data: updated, error: updateError } = await admin
    .from("partner_ad_payment_orders")
    .update({
      proof_path: path,
      proof_submitted_at: new Date().toISOString(),
      proof_submitted_by: user.id,
      proof_mime_type: file.type,
      proof_size_bytes: file.size,
    })
    .eq("id", order.id)
    .eq("account_id", order.account_id)
    .eq("payment_method", "BANK_TRANSFER")
    .eq("status", "PENDING")
    .is("proof_path", null)
    .select("id")
    .maybeSingle();

  if (updateError || !updated) {
    await admin.storage.from("partner-payment-proofs").remove([path]);
    return NextResponse.json({ error: "A ordem foi alterada ou já recebeu um comprovativo. Actualize a página." }, { status: 409 });
  }

  return NextResponse.json({ ok: true, message: "Comprovativo recebido para verificação. O pagamento continua pendente até confirmação da equipa." });
}
