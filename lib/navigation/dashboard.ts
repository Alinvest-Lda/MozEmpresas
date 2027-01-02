export type DashboardNavLink = readonly [href: string, label: string];
type DashboardNavGroup = { label: string; links: DashboardNavLink[] };

export const dashboardNavGroups: DashboardNavGroup[] = [
  { label: "Início", links: [["/dashboard","Painel"],["/dashboard/notificacoes","Notificações"]] },
  { label: "Explorar", links: [["/pesquisa","Pesquisar em tudo"],["/empresas","Directório de empresas"],["/profissionais","Profissionais"],["/repositorio","Repositório"],["/dashboard/guardados","Guardados"]] },
  { label: "Rede profissional", links: [["/dashboard/rede","Perfil e ligações"],["/dashboard/rede/empresa","Relações da empresa"]] },
  { label: "Empresas", links: [["/dashboard/empresas","Presença da empresa"],["/dashboard/confianca","Verificação e dossiers"],["/dashboard/confianca/recomendacoes","Cartas de recomendação"]] },
  { label: "Produtos e serviços", links: [["/dashboard/marketplace","Comprar e vender"],["/dashboard/publicidade","Publicidade"],["/dashboard/servicos","Serviços MozEmpresas"],["/dashboard/monetizacao","Planos e pedidos"],["/dashboard/monetizacao/creditos","Créditos"],["/dashboard/financeiro","Gestão financeira"]] },
  { label: "Oportunidades", links: [["/dashboard/oportunidades","As minhas publicações"],["/dashboard/candidaturas","As minhas candidaturas"],["/dashboard/recomendacoes","Recomendações"]] },
  { label: "Conta e acessos", links: [["/dashboard/conta","A minha conta"],["/dashboard/acessos","Acessos e equipa"],["/dashboard/suporte","Suporte"]] },
];

const allDashboardNavLinks: DashboardNavLink[] = [];
for (const group of dashboardNavGroups) {
  for (const link of group.links) allDashboardNavLinks.push(link);
}

export function isDashboardNavActive(pathname: string, href: string) {
  if (href === "/dashboard") return pathname === href;
  const hasMoreSpecificMatch = allDashboardNavLinks
    .some(([candidate]) => candidate !== href
      && candidate.length > href.length
      && candidate.startsWith(href + "/")
      && (pathname === candidate || pathname.startsWith(candidate + "/")));
  return !hasMoreSpecificMatch && (pathname === href || pathname.startsWith(href + "/"));
}
