"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { purchasePlatformService } from "@/lib/services/checkout-actions";
import styles from "@/components/operations.module.css";

/** The request supplies the payment key, so repeating the click can never create a second charge. */
export function TrustPaymentForm({ serviceId, businessId, paymentKey, savedMsisdn, mpesaAvailable, mpesaTestMode }: { serviceId: string; businessId: string; paymentKey: string; savedMsisdn: string; mpesaAvailable: boolean; mpesaTestMode: boolean }) {
  const router = useRouter();
  const [method, setMethod] = useState("CREDITS");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [done, setDone] = useState("");

  async function pay(form: HTMLFormElement) {
    setBusy(true); setError("");
    try {
      const result = await purchasePlatformService(new FormData(form));
      if (result.error) {
        setError(result.error);
        // A refused payment gives the request a new key; the next attempt must use it.
        router.refresh();
        return;
      }
      setDone("pending" in result && result.pending ? "O pagamento foi pedido e aguarda confirmação. Não repita; acompanhe em Gestão financeira." : "Pagamento confirmado.");
      router.refresh();
    } catch {
      setError("Não foi possível confirmar o resultado. Actualize a página antes de tentar novamente.");
    } finally {
      setBusy(false);
    }
  }

  if (done) return <p role="status" className="account-success">{done} <Link href="/dashboard/financeiro">Ver gestão financeira</Link></p>;
  return <form className={styles.form} onSubmit={(event) => { event.preventDefault(); void pay(event.currentTarget); }}>
    <input type="hidden" name="serviceId" value={serviceId} /><input type="hidden" name="businessId" value={businessId} /><input type="hidden" name="purchaseKey" value={paymentKey} />
    <label>Forma de pagamento<select name="paymentMethod" value={method} onChange={(event) => setMethod(event.target.value)}><option value="CREDITS">Créditos</option>{mpesaAvailable ? <option value="MPESA">M-Pesa{mpesaTestMode ? " (teste)" : ""}</option> : null}</select></label>
    {method === "MPESA" ? <label>Número M-Pesa<input name="customerMsisdn" inputMode="numeric" autoComplete="tel" maxLength={12} defaultValue={savedMsisdn} placeholder="258841234567" required pattern="2588[45][0-9]{7}" title="Use o formato 258XXXXXXXXX" /></label> : null}
    {error ? <p role="alert" className={`${styles.error} ${styles.wide}`}>{error}</p> : null}
    <div className={styles.actions}><button className="btn primary" type="submit" disabled={busy}>{busy ? "A processar…" : "Pagar"}</button>{method === "CREDITS" ? <Link className="btn" href="/dashboard/monetizacao/creditos">Comprar créditos</Link> : null}</div>
  </form>;
}
