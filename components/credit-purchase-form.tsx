"use client";

import { AttachmentInput } from "@/components/attachment-input";
import { useState } from "react";
import { requestCreditPurchase } from "@/lib/credit-purchases/actions";

type Package = { id: string; code: string; name: string; credit_volume: number; price_mzn: number | string };

function money(value: number | string) {
  return Number(value).toLocaleString("pt-MZ", { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + " MZN";
}

export function CreditPurchaseForm({
  businesses,
  packages,
  mpesaAvailable,
  mpesaTestMode,
}: {
  businesses: { id: string; name: string }[];
  packages: Package[];
  mpesaAvailable: boolean;
  mpesaTestMode: boolean;
}) {
  const [packageId, setPackageId] = useState(packages[0]?.id ?? "");
  const [businessId, setBusinessId] = useState(businesses[0]?.id ?? "");
  const [paymentMethod, setPaymentMethod] = useState(mpesaAvailable ? "MPESA" : "BANK_TRANSFER");
  const selected = packages.find((item) => item.id === packageId) ?? packages[0];

  if (!packages.length || !businesses.length) return null;

  return (
    <form action={requestCreditPurchase} className="credit-purchase-form" encType="multipart/form-data">
      <input type="hidden" name="package_id" value={packageId} />
      <input type="hidden" name="business_id" value={businessId} />
      <section className="credit-purchase-panel">
        <div className="credit-purchase-heading">
          <div>
            <span className="dashboard-kicker">1 · Empresa</span>
            <h3>Onde quer carregar os créditos?</h3>
          </div>
          <select value={businessId} onChange={(event) => setBusinessId(event.target.value)} aria-label="Empresa">
            {businesses.map((business) => <option key={business.id} value={business.id}>{business.name}</option>)}
          </select>
        </div>
        <div className="credit-package-grid">
          {packages.map((item) => (
            <button
              key={item.id}
              type="button"
              className={"credit-package-option" + (item.id === packageId ? " selected" : "")}
              onClick={() => setPackageId(item.id)}
            >
              <span>{item.name}</span>
              <strong>{item.credit_volume.toLocaleString("pt-MZ")}</strong>
              <small>créditos</small>
              <b>{money(item.price_mzn)}</b>
              <em>{(Number(item.price_mzn) / item.credit_volume).toLocaleString("pt-MZ", { minimumFractionDigits: 2, maximumFractionDigits: 2 })} MZN/crédito</em>
            </button>
          ))}
        </div>
      </section>

      <section className="credit-purchase-checkout">
        <div>
          <span className="dashboard-kicker">2 · Pagamento</span>
          <h3>{selected?.name}</h3>
          <p>{selected?.credit_volume.toLocaleString("pt-MZ")} créditos · {money(selected?.price_mzn ?? 0)}</p>
        </div>
        <div className="credit-checkout-fields">
          <label>
            Forma de pagamento
            <select name="payment_method" value={paymentMethod} onChange={(event) => setPaymentMethod(event.target.value)}>
              {mpesaAvailable ? <option value="MPESA">M-Pesa{mpesaTestMode ? " (teste)" : ""}</option> : null}
              <option value="BANK_TRANSFER">Transferência bancária</option>
            </select>
          </label>
          {paymentMethod === "MPESA" ? (
            <label>
              Número M-Pesa para receber o pedido de pagamento
              <input
                name="mpesa_msisdn"
                type="tel"
                inputMode="numeric"
                autoComplete="tel"
                placeholder="25884XXXXXXXX ou 25885XXXXXXXX"
                pattern="2588[45][0-9]{7}"
                maxLength={12}
                required
              />
              <small>{mpesaTestMode ? "Modo de teste: só é aceite o número de teste autorizado." : "Introduza o número no formato 258XXXXXXXXX."}</small>
            </label>
          ) : null}
          <label>
            Observação <span>(opcional)</span>
            <input name="notes" placeholder="Referência ou instrução adicional" />
          </label>
          {paymentMethod === "BANK_TRANSFER" ? (
            <label className="credit-proof-field">
              <span>Comprovativo <span>(obrigatório na transferência)</span></span>
              <div className="credit-upload-zone">
                <AttachmentInput name="proof" accept="image/jpeg,image/png,image/webp,application/pdf" required />
                <strong>Carregar comprovativo</strong>
                <small>PDF, JPG, PNG ou WEBP · máximo 4 MB</small>
              </div>
            </label>
          ) : null}
        </div>
        <div className="credit-checkout-action">
          <p>
            {paymentMethod === "MPESA"
              ? "Receberá um pedido de pagamento no número indicado. Se o resultado não for imediato, consulte o estado antes de repetir. O saldo só é creditado depois de o pagamento ser confirmado."
              : "Anexe o comprovativo da transferência. O saldo só será creditado após validação administrativa."}
          </p>
          <button className="btn primary" type="submit">Solicitar compra →</button>
        </div>
      </section>
    </form>
  );
}
