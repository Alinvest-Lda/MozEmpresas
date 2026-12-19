"use client";

import { useActionState } from "react";
import { respondToPlatformServiceRequest } from "@/lib/services/actions";

type ActionState = { success?: boolean; decision?: string; error?: string };

export function PlatformServiceRequestActions({
  requestId,
  status,
  quotedPrice,
  quoteExpiresAt,
}: {
  requestId: string;
  status: string;
  quotedPrice: number | string | null;
  quoteExpiresAt: string | null;
}) {
  const [state, action, pending] = useActionState<ActionState, FormData>(
    async (_previous, formData) => respondToPlatformServiceRequest(formData),
    {},
  );
  const quoteExpired = Boolean(quoteExpiresAt && new Date(quoteExpiresAt).getTime() <= Date.now());
  const canAccept = status === "QUOTED" && quotedPrice != null && Number(quotedPrice) > 0 && !quoteExpired;
  const canCancel = ["REQUESTED", "UNDER_REVIEW", "QUOTED", "ACCEPTED"].includes(status);

  if (!canAccept && !canCancel && !state.error) return null;

  return (
    <div className="service-request-actions">
      <form action={action}>
        <input type="hidden" name="requestId" value={requestId} />
        {state.error ? <p className="service-form-error" role="alert">{state.error}</p> : null}
        {state.success ? (
          <p className="notice" role="status">
            {state.decision === "ACCEPT" ? "Proposta aceite. A equipa irá iniciar a execução e actualizar o estado." : "Pedido cancelado."}
          </p>
        ) : (
          <div className="service-form-submit">
            {canAccept ? <button className="btn primary" type="submit" name="decision" value="ACCEPT" disabled={pending}> {pending ? "A actualizar…" : "Aceitar proposta"} </button> : null}
            {quoteExpired ? <p className="service-form-error" role="status">O prazo de aceitação terminou. Peça uma proposta actualizada à equipa.</p> : null}
            {canCancel ? <button className="btn" type="submit" name="decision" value="CANCEL" disabled={pending}>Cancelar pedido</button> : null}
          </div>
        )}
      </form>
    </div>
  );
}
