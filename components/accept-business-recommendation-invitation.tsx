"use client";

import { useState } from "react";
import { acceptBusinessRecommendationInvitation } from "@/lib/businesses/recommendation-actions";

export function AcceptBusinessRecommendationInvitation({
  token, businesses,
}: { token: string; businesses: {id:string;name:string}[] }) {
  const [businessId, setBusinessId] = useState("");
  const [notice, setNotice] = useState("");
  const [busy, setBusy] = useState(false);

  async function accept() {
    setBusy(true); setNotice("");
    const form = new FormData();
    form.set("token", token);
    form.set("recommenderBusinessId", businessId);
    const result = await acceptBusinessRecommendationInvitation(form);
    setBusy(false);
    if (result?.error) { setNotice(result.error); return; }
    if (result?.success) {
      window.location.assign("/dashboard/empresas/" + businessId);
    }
  }

  return (
    <div className="responsive-form-card">
      <label htmlFor="recommenderBusinessId">Empresa que irá responder</label>
      <select id="recommenderBusinessId" value={businessId} onChange={(event) => setBusinessId(event.target.value)} required>
        <option value="">Seleccione a empresa</option>
        {businesses.map((business) => <option key={business.id} value={business.id}>{business.name}</option>)}
      </select>
      {notice && <p className="notice" role="alert">{notice}</p>}
      <button className="btn primary" type="button" disabled={busy || !businessId} onClick={() => void accept()}>
        {busy ? "A processar..." : "Aceitar convite e continuar"}
      </button>
    </div>
  );
}
