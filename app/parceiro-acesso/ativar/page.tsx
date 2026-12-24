import Link from "next/link";

export default function PartnerActivationRetired() {
  return (
    <main className="auth-page">
      <div className="auth-shell">
        <section className="auth-card">
          <span className="eyebrow">MozEmpresas · Parcerias</span>
          <h1>Acesso externo descontinuado</h1>
          <p className="notice">A gestão de parcerias passou a ser realizada directamente pela equipa interna do MozEmpresas. Convites e activações de contas externas já não estão disponíveis.</p>
          <Link href="/">Voltar ao MozEmpresas</Link>
        </section>
      </div>
    </main>
  );
}
