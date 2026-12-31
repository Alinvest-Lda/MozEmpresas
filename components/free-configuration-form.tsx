"use client";

import { useActionState } from "react";
import { requestFreeConfiguration } from "@/lib/businesses/trust-actions";

type State = { success?: boolean; error?: string };

export function FreeConfigurationForm({ serviceId, businesses }: { serviceId: string; businesses: { id: string; name: string }[] }) {
  const [state, action, pending] = useActionState<State, FormData>(async (_, formData) => requestFreeConfiguration(formData), {});
  if (state.success) return <div className="service-request-success" role="status"><span className="service-success-icon">✓</span><div><strong>Pedido recebido, sem custo.</strong><p>A equipa vai atribuir um responsável. Acompanhe em Serviços MozEmpresas.</p></div></div>;
  return <form action={action} className="service-request-form">
    <input type="hidden" name="serviceId" value={serviceId} />
    <div className="service-form-heading"><span className="dashboard-kicker">Sem custo para a sua empresa</span><h3>Pedir configuração</h3><p>Este serviço está incluído para empresas parceiras, patrocinadoras e do grupo.</p></div>
    <label><span>Empresa</span><select name="businessId">{businesses.map((business) => <option value={business.id} key={business.id}>{business.name}</option>)}</select></label>
    <label><span>O que precisa de configurar</span><textarea name="notes" rows={4} required minLength={10} maxLength={2000} /></label>
    {state.error ? <p role="alert" className="service-form-error">{state.error}</p> : null}
    <div className="service-form-submit"><button className="btn primary" type="submit" disabled={pending}>{pending ? "A enviar…" : "Enviar pedido →"}</button></div>
  </form>;
}
