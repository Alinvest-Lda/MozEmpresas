import Link from "next/link";
import { NavIcon } from "@/components/nav-icon";
import { signOut } from "@/lib/auth/actions";

/** Who is signed in and the way out, always visible under the side navigation. */
export function AccountFoot({ name, detail }: { name: string; detail?: string }) {
  return (
    <div className="account-foot">
      <Link href="/dashboard/conta" className="account-foot-person" title="A minha conta">
        <span className="account-foot-avatar" aria-hidden="true">{name.trim().slice(0, 1).toUpperCase() || "C"}</span>
        <span className="account-foot-text"><strong>{name}</strong>{detail ? <small>{detail}</small> : null}</span>
      </Link>
      <form action={signOut}><button type="submit" className="account-foot-exit" title="Terminar sessão"><NavIcon name="exit" /><span>Sair</span></button></form>
    </div>
  );
}
