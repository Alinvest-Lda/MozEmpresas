"use client";

import { useActionState } from "react";
import {
  confirmSecondFactor, disableSecondFactor, startSecondFactor, verifySecondFactor,
  type ChallengeState, type EnrolmentState,
} from "@/lib/auth/second-factor-actions";

function CodeField({ id }: { id: string }) {
  return <div className="field">
    <label htmlFor={id}>Código de 6 algarismos</label>
    <input id={id} name="code" inputMode="numeric" autoComplete="one-time-code" pattern="[0-9 ]{6,7}" maxLength={7} required />
  </div>;
}

export function SecondFactorChallengeForm({ next }: { next?: string }) {
  const [state, action, pending] = useActionState<ChallengeState, FormData>(verifySecondFactor, {});
  return <form action={action} style={{ marginTop: 24 }}>
    {next ? <input type="hidden" name="next" value={next} /> : null}
    <CodeField id="second-factor-code" />
    {state.error ? <p role="alert" className="notice" style={{ marginBottom: 16 }}>{state.error}</p> : null}
    <button className="btn primary full" disabled={pending}>{pending ? "A verificar…" : "Continuar"}</button>
  </form>;
}

export function SecondFactorSetup() {
  const [key, start, starting] = useActionState<EnrolmentState, FormData>(startSecondFactor, {});
  const [state, confirm, confirming] = useActionState<EnrolmentState, FormData>(confirmSecondFactor, {});
  if (!key.factorId) return <form action={start}>
    {key.error ? <p role="alert" className="notice" style={{ marginBottom: 16 }}>{key.error}</p> : null}
    <button className="btn primary" disabled={starting}>{starting ? "A preparar…" : "Activar verificação em dois passos"}</button>
  </form>;
  return <div className="second-factor-setup">
    {/* eslint-disable-next-line @next/next/no-img-element -- inline key image, never fetched */}
    <img src={key.qrCode} alt="Código QR para a aplicação de códigos" width={200} height={200} />
    <div>
      <ol>
        <li>Abra uma aplicação de códigos no telemóvel, como Google Authenticator ou Microsoft Authenticator.</li>
        <li>Leia o código QR ou escreva a chave <code>{key.secret}</code>.</li>
        <li>Escreva aqui o código que a aplicação mostra.</li>
      </ol>
      <form action={confirm}>
        <input type="hidden" name="factorId" value={key.factorId} />
        <CodeField id="second-factor-confirm" />
        {state.error ? <p role="alert" className="notice" style={{ marginBottom: 16 }}>{state.error}</p> : null}
        <button className="btn primary" disabled={confirming}>{confirming ? "A confirmar…" : "Confirmar e activar"}</button>
      </form>
    </div>
  </div>;
}

export function SecondFactorDisableForm() {
  const [state, action, pending] = useActionState<ChallengeState, FormData>(disableSecondFactor, {});
  return <form action={action}>
    <CodeField id="second-factor-disable" />
    {state.error ? <p role="alert" className="notice" style={{ marginBottom: 16 }}>{state.error}</p> : null}
    <button className="btn" disabled={pending}>{pending ? "A desactivar…" : "Desactivar"}</button>
  </form>;
}
