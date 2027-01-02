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

const superAdminNavGroups: DashboardNavGroup[] = [
  { label: "Administração global", links: [["/dashboard/admin","Visão geral"],["/dashboard/admin/usuarios","Utilizadores"],["/dashboard/admin/empresas","Empresas"],["/dashboard/admin/confianca","Verificação e dossiers"],["/dashboard/admin/oportunidades","Oportunidades"],["/dashboard/admin/publicidade","Publicidade"],["/dashboard/admin/suporte","Atendimentos"],["/dashboard/admin/contactos","Mensagens de contacto"],["/dashboard/admin/catalogo","Catálogo e preços"],["/dashboard/admin/monetizacao","Monetização"],["/dashboard/admin/configuracoes/mpesa","API M-Pesa"],["/dashboard/admin/parceiros","Gestão de parceiros"]] },
  { label: "Conta", links: [["/dashboard/notificacoes","Notificações"],["/dashboard/conta","A minha conta"]] },
];

export type WorkspaceNavAccess = { platformAccess?: string | null; canViewPlatformDashboard?: boolean; canViewPartners?: boolean; canManagePartners?: boolean; canManageCommercial?: boolean };

/** What the signed-in person sees in the side navigation, at any width. */
export function workspaceNavGroups({ platformAccess, canViewPlatformDashboard, canViewPartners, canManagePartners, canManageCommercial }: WorkspaceNavAccess): DashboardNavGroup[] {
  if (platformAccess === "super_admin") return superAdminNavGroups;
  const platform: DashboardNavLink[] = [];
  if (platformAccess) {
    if (canViewPlatformDashboard) platform.push(["/dashboard/admin","Operação interna"]);
    if (canViewPartners) platform.push(["/dashboard/admin/parceiros","Gestão de parceiros"]);
    if (canManagePartners) platform.push(["/dashboard/admin/parceiros/controlo","Controlo de parceiros"]);
    if (canManageCommercial) platform.push(["/dashboard/admin/parceiros/reconciliacao","Conciliação de parceiros"]);
  }
  return platform.length ? [...dashboardNavGroups, { label: "Plataforma", links: platform }] : dashboardNavGroups;
}

/** Only the most specific link of the navigation marks the current page. */
export function isWorkspaceNavActive(groups: DashboardNavGroup[], pathname: string, href: string) {
  const covers = (candidate: string) => pathname === candidate || (candidate !== "/dashboard" && candidate !== "/dashboard/admin" && pathname.startsWith(candidate + "/"));
  return covers(href) && !groups.some((group) => group.links.some(([candidate]) => candidate.length > href.length && candidate.startsWith(href + "/") && covers(candidate)));
}
