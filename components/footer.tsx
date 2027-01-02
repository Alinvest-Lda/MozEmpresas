"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

export function Footer() {
  const pathname = usePathname();
  const authenticatedArea = pathname === "/dashboard" || pathname.startsWith("/dashboard/");
  if (authenticatedArea) return null;
  return <footer className="site-footer">
    <div className="container footer-grid">
      <div className="footer-brand"><div className="footer-logo">Moz<span>Empresas</span></div><p>Ecossistema empresarial de Moçambique para descobrir empresas, ofertas e oportunidades — e para organizações comunicarem, posicionarem-se e compreenderem o mercado.</p></div>
      <div><h3>Explorar</h3><Link href="/empresas">Empresas</Link><Link href="/marketplace">Produtos e serviços</Link><Link href="/oportunidades">Oportunidades</Link><Link href="/profissionais">Profissionais</Link><Link href="/repositorio">Repositório</Link></div>
      <div><h3>Para utilizadores</h3><Link href="/registo">Criar conta</Link><Link href="/login">Entrar</Link><Link href="/empresas">Encontrar empresas</Link><Link href="/marketplace">Encontrar ofertas</Link></div>
      <div><h3>Organizações</h3><Link href="/parceiros">Colaboração institucional</Link><Link href="/parceiros#servicos">Publicidade e estudos</Link><Link href="/parceiros#inteligencia">Inteligência de mercado</Link><Link href="/contactos">Falar com a equipa</Link></div>
    </div>
    <div className="container footer-bottom"><span>© {new Date().getFullYear()} MozEmpresas. Todos os direitos reservados.</span><div><Link href="/termos">Termos</Link><Link href="/privacidade">Privacidade</Link></div></div>
  </footer>;
}
