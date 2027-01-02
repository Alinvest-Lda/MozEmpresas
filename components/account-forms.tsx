"use client";

import Link from "next/link";
import { useActionState } from "react";
import { updateAccountStatus, updatePassword, updateProfile } from "@/lib/account/actions";
import type { AccountState } from "@/lib/account/actions";

export function ProfileForm({ initial }: { initial: { fullName: string; location: string; website: string; bio: string; mpesaMsisdn: string } }) {
  const [state, action, pending] = useActionState<AccountState, FormData>(updateProfile, {});
  return <form action={action} className="account-form">
    <div className="account-form-grid">
      <label><span>Nome</span><input name="fullName" defaultValue={initial.fullName} required /></label>
      <label><span>Localização</span><input name="location" defaultValue={initial.location} placeholder="Maputo, Moçambique" /></label>
      <label className="account-field-wide"><span>Website</span><input name="website" type="url" defaultValue={initial.website} placeholder="https://..." /></label>
    </div>
    <label><span>Apresentação</span><textarea name="bio" rows={4} defaultValue={initial.bio} placeholder="Uma breve apresentação sobre si." /></label>
    <div className="account-form-grid">
      <label><span>Número M-Pesa para pagamentos</span><input name="mpesaMsisdn" inputMode="numeric" autoComplete="tel" maxLength={12} defaultValue={initial.mpesaMsisdn} placeholder="258841234567" aria-describedby="mpesa-msisdn-help" /></label>
    </div>
    <p id="mpesa-msisdn-help" className="form-hint">Número privado usado quando paga serviços no MozEmpresas. Introduza o formato internacional, por exemplo 258841234567. Não será publicado no perfil da empresa.</p>
    {state.error && <p className="notice">{state.error}</p>}{state.success && <p className="account-success">{state.success}</p>}
    <button className="btn primary" disabled={pending}>{pending ? "A guardar..." : "Guardar alterações"}</button>
  </form>;
}

export function PasswordForm() {
  const [state, action, pending] = useActionState<AccountState, FormData>(updatePassword, {});
  return <form action={action} className="account-form">
    <div className="account-form-grid">
      <label><span>Nova password</span><input name="password" type="password" minLength={8} maxLength={128} pattern="(?=.*[a-z])(?=.*[A-Z])(?=.*[0-9])(?=.*[^A-Za-z0-9\\s]).{8,128}" required /></label>
      <label><span>Confirmar password</span><input name="confirmPassword" type="password" minLength={8} maxLength={128} pattern="(?=.*[a-z])(?=.*[A-Z])(?=.*[0-9])(?=.*[^A-Za-z0-9\\s]).{8,128}" required /></label>
    </div>
    {state.error && <p className="notice">{state.error}</p>}{state.success && <p className="account-success">{state.success}</p>}
    <button className="btn primary" disabled={pending}>{pending ? "A actualizar..." : "Alterar password"}</button>
  </form>;
}

export function AccountStatusForm({ status }: { status: "ACTIVE" | "INACTIVE" | "DELETED" }) {
  const [state, action, pending] = useActionState<AccountState, FormData>(updateAccountStatus, {});
  function confirmStatusChange(event: React.FormEvent<HTMLFormElement>) {
    const submitter = (event.nativeEvent as SubmitEvent).submitter as HTMLButtonElement | null;
    if (submitter?.value === "DELETED" && !window.confirm("Solicitar a eliminação vai bloquear a utilização normal da sua conta. Este pedido não apaga imediatamente os dados nem a conta de autenticação. Pretende continuar?")) {
      event.preventDefault();
    }
  }
  return <form action={action} onSubmit={confirmStatusChange} className="account-status-buttons">
    <button className="btn" type="submit" name="status" value="ACTIVE" disabled={pending || status === "DELETED"}>Activar</button>
    <button className="btn" type="submit" name="status" value="INACTIVE" disabled={pending || status === "DELETED"}>Desactivar</button>
    <button className="btn danger" type="submit" name="status" value="DELETED" disabled={pending || status === "DELETED"}>Solicitar eliminação</button>
    {state.error && <p className="notice">{state.error}</p>}{state.success && <p className="account-success">{state.success}</p>}{state.success?.startsWith("Conta activada") && <Link className="text-link" href="/dashboard">Ir ao painel →</Link>}
  </form>;
}
