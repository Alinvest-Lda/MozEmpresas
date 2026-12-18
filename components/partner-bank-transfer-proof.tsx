"use client";

import { useState, type FormEvent } from "react";
import { useRouter } from "next/navigation";

export function PartnerBankTransferProof({ orderId, submittedAt }: { orderId: string; submittedAt: string | null }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [success, setSuccess] = useState("");

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy || submittedAt) return;
    setBusy(true); setError(""); setSuccess("");
    const form = new FormData(event.currentTarget);
    form.set("order_id", orderId);
    try {
      const response = await fetch("/api/parceiro/publicidade/comprovativo", { method: "POST", body: form });
      const result = await response.json();
      if (!response.ok) { setError(result.error || "Não foi possível enviar o comprovativo."); return; }
      setSuccess(result.message || "Comprovativo recebido para verificação.");
      router.refresh();
    } catch {
      setError("Não foi possível contactar o servidor. Verifique a ligação e tente novamente.");
    } finally { setBusy(false); }
  }

  if (submittedAt) return <div className="partner-proof-status" role="status">
    <strong>Comprovativo recebido</strong>
    <span>Submetido em {new Date(submittedAt).toLocaleString("pt-MZ", { timeZone: "Africa/Maputo" })}. O pagamento permanece pendente até verificação e confirmação pela equipa.</span>
  </div>;

  return <form className="partner-proof-form" onSubmit={submit} aria-busy={busy}>
    <label>Comprovativo da transferência
      <input name="proof" type="file" accept="application/pdf,image/jpeg,image/png" required disabled={busy}/>
      <small>PDF, JPG ou PNG · máximo 10 MB. O envio não confirma nem activa a campanha.</small>
    </label>
    {error ? <p role="alert" aria-live="assertive">{error}</p> : null}
    {success ? <p role="status" aria-live="polite">{success}</p> : null}
    <button className="btn" type="submit" disabled={busy}>{busy ? "A enviar comprovativo…" : "Enviar comprovativo para verificação"}</button>
  </form>;
}
