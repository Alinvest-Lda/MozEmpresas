"use client";

import { useActionState } from "react";
import Link from "next/link";
import type { AuthState } from "@/lib/auth/actions";

type Props = {
  action: (state: AuthState, formData: FormData) => Promise<AuthState>;
  mode: "login" | "signup";
  next?: string;
};

export function AuthForm({ action, mode, next }: Props) {
  const [state, formAction, pending] = useActionState(action, {});
  const signup = mode === "signup";

  return (
    <form action={formAction} style={{ marginTop: 24 }}>
      {next && !signup && <input type="hidden" name="next" value={next} />}

      {signup && (
        <div className="field">
          <label htmlFor="fullName">Nome completo</label>
          <input id="fullName" name="fullName" autoComplete="name" required />
        </div>
      )}

      <div className="field">
        <label htmlFor="email">Email</label>
        <input id="email" name="email" type="email" autoComplete="email" required />
      </div>

      <div className="field">
        <label htmlFor="password">Password</label>
        <input
          id="password"
          name="password"
          type="password"
          autoComplete={signup ? "new-password" : "current-password"}
          minLength={signup ? 8 : undefined}
          maxLength={128}
          pattern={signup ? "(?=.*[a-z])(?=.*[A-Z])(?=.*[0-9])(?=.*[^A-Za-z0-9\\s]).{8,128}" : undefined}
          title={signup ? "Use 8 a 128 caracteres, com maiúsculas, minúsculas, números e um carácter especial." : undefined}
          required
        />
      </div>

      {!signup && (
        <>
          <p className="muted" style={{ margin: "4px 0 10px", fontSize: 13 }}>
            Depois de entrar, pode usar as capacidades disponíveis para a sua conta e empresa.
          </p>
          <p className="muted" style={{ margin: "0 0 16px", fontSize: 13 }}>
            <Link href="/recuperar-password">Esqueceu-se da password?</Link>
          </p>
        </>
      )}

      {signup && (
        <div className="notice" style={{ marginBottom: 16 }}>
          <strong>Uma conta, várias possibilidades.</strong><br />
          <span> A password deve ter 8 a 128 caracteres e combinar maiúsculas, minúsculas, números e um carácter especial.</span>
          <br />
          Antes de criar a conta, a password também é verificada contra registos públicos de credenciais comprometidas. Depois do registo poderá criar ou associar a sua empresa e comprar, vender, publicar ofertas e participar em oportunidades.
        </div>
      )}

      {signup && (
        <p className="muted" style={{ margin: "0 0 16px", fontSize: 13 }}>
          Consulte os <Link href="/termos" target="_blank"><u>Termos de Utilização</u></Link> e a <Link href="/privacidade" target="_blank"><u>Política de Privacidade</u></Link> antes de criar a conta.
        </p>
      )}

      {state.error && (
        <p role="alert" className="notice" style={{ marginBottom: 16 }}>
          {state.error}
        </p>
      )}

      <button className="btn primary full" disabled={pending}>
        {pending ? "A processar..." : signup ? "Criar conta" : "Entrar"}
      </button>
    </form>
  );
}
