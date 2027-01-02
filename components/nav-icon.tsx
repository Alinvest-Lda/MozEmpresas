/** Line icons of the private navigation and of the search controls: one drawing per meaning. */
const icons = {
  home: "M4 11 12 4l8 7M6 9.5V20h12V9.5M10 20v-6h4v6",
  bell: "M6 16V11a6 6 0 0 1 12 0v5l1.5 2h-15zM10 21h4",
  search: "M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM16 16l4.5 4.5",
  pin: "M12 21s7-6.2 7-11a7 7 0 1 0-14 0c0 4.8 7 11 7 11zM12 12.5a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5z",
  building: "M5 21V4h10v17M15 9h4v12M3 21h18M8 8h4M8 12h4M8 16h4",
  people: "M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7zM2.5 20c0-3.6 2.9-6 6.5-6s6.5 2.4 6.5 6M16 4.3a3.5 3.5 0 0 1 0 6.4M18 14.6c2.1.8 3.5 2.7 3.5 5.4",
  person: "M12 11.5a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4.5 20.5c0-4 3.4-6.5 7.5-6.5s7.5 2.5 7.5 6.5",
  book: "M5 4h11a3 3 0 0 1 3 3v13H8a3 3 0 0 1-3-3zM5 17a3 3 0 0 1 3-3h11M9 8h6",
  bookmark: "M7 4h10v16l-5-4-5 4z",
  link: "M10 14a4 4 0 0 0 6 .4l3-3a4 4 0 0 0-5.7-5.7l-1.2 1.2M14 10a4 4 0 0 0-6-.4l-3 3a4 4 0 0 0 5.7 5.7l1.2-1.2",
  shield: "M12 3l8 3v6c0 4.6-3.3 7.8-8 9-4.7-1.2-8-4.4-8-9V6zM8.5 12l2.5 2.5 4.5-5",
  letter: "M6 3h8l4 4v14H6zM14 3v4h4M9 12h6M9 16h4",
  bag: "M5 8h14l-1 12H6zM9 8V7a3 3 0 0 1 6 0v1",
  megaphone: "M4 10v4h3l9 4.5v-13L7 10zM8 14.5 9.5 20M19 9.5a3.5 3.5 0 0 1 0 5",
  tools: "M14.5 6.5a4 4 0 0 1 5-2.3L17 6.7l.3 2L19.4 9 22 6.6a4 4 0 0 1-5.8 4.2L8 19a2.1 2.1 0 0 1-3-3l8.2-8.2c-.1-.4 1.3-1.3 1.3-1.3z",
  list: "M9 6h11M9 12h11M9 18h11M4.5 6h.01M4.5 12h.01M4.5 18h.01",
  coins: "M9 12c3.3 0 6-1.3 6-3s-2.7-3-6-3-6 1.3-6 3 2.7 3 6 3zM3 9v6c0 1.7 2.7 3 6 3s6-1.3 6-3V9M15 10.5c3.3 0 6 1.1 6 2.7s-2.7 2.8-6 2.8M21 13.2V17c0 1.7-2.7 3-6 3-1.3 0-2.6-.2-3.6-.6",
  wallet: "M4 7h15v13H4zM4 7l11-3.5V7M15 12h4v3h-4z",
  flag: "M6 21V4M6 4h12l-2.5 4L18 12H6",
  send: "M21 3 10 14M21 3l-7 18-4-7-7-4z",
  spark: "M12 3l2 6.5L20.5 12 14 14.5 12 21l-2-6.5L3.5 12 10 9.5z",
  key: "M8 15.5a4.5 4.5 0 1 0 0-9 4.5 4.5 0 0 0 0 9zM12.5 11H21v3.5M17 11v3",
  help: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.7.3-1 .8-1 1.7M12 16.8h.01",
  chart: "M4 20h16M7 16v-5M12 16V6M17 16v-8",
  star: "M12 4l2.5 5.2 5.5.8-4 4 1 5.7-5-2.7-5 2.7 1-5.7-4-4 5.5-.8z",
  mail: "M4 6h16v12H4zM4 7l8 6 8-6",
  tag: "M4 4h8l8.5 8.5-7.5 7.5L4 12zM8.2 8.2h.01",
  repeat: "M17 3l3 3-3 3M20 6H8a4 4 0 0 0-4 4v1M7 21l-3-3 3-3M4 18h12a4 4 0 0 0 4-4v-1",
  handshake: "M3 8l4-2 5 2 5-2 4 2v7l-3 1-5 4-6-4-4-1zM12 8l-3 4 2 1.5 3-2 4 4",
  scale: "M12 4v16M7 20h10M5 7h14M5 7l-2.5 6a2.7 2.7 0 0 0 5 0zM19 7l-2.5 6a2.7 2.7 0 0 0 5 0z",
  phone: "M8 3h8v18H8zM11 18h2",
  alert: "M12 4 2.5 20h19zM12 10v4.5M12 17.3h.01",
  storage: "M4 5h16v6H4zM4 13h16v6H4zM7.5 8h.01M7.5 16h.01",
  layout: "M4 4h16v16H4zM4 9h16M10 9v11",
  exit: "M14 4H5v16h9M10 12h11M17.5 8.5 21 12l-3.5 3.5",
  menu: "M4 7h16M4 12h16M4 17h16",
  close: "M6 6l12 12M18 6 6 18",
} as const;

export type NavIconName = keyof typeof icons;

const iconByHref: Record<string, NavIconName> = {
  "/dashboard": "home", "/dashboard/notificacoes": "bell", "/pesquisa": "search", "/empresas": "building", "/profissionais": "people",
  "/repositorio": "book", "/dashboard/guardados": "bookmark", "/dashboard/rede": "people", "/dashboard/rede/empresa": "link",
  "/dashboard/empresas": "building", "/dashboard/confianca": "shield", "/dashboard/confianca/recomendacoes": "letter",
  "/dashboard/marketplace": "bag", "/dashboard/publicidade": "megaphone", "/dashboard/servicos": "tools", "/dashboard/monetizacao": "list",
  "/dashboard/monetizacao/creditos": "coins", "/dashboard/financeiro": "wallet", "/dashboard/oportunidades": "flag",
  "/dashboard/candidaturas": "send", "/dashboard/recomendacoes": "spark", "/dashboard/conta": "person", "/dashboard/acessos": "key",
  "/dashboard/suporte": "help",
  "/dashboard/admin": "chart", "/dashboard/admin/empresas": "building", "/dashboard/admin/ofertas": "bag", "/dashboard/admin/oportunidades": "flag",
  "/dashboard/admin/avaliacoes": "star", "/dashboard/admin/confianca": "shield", "/dashboard/admin/suporte": "help", "/dashboard/admin/contactos": "mail",
  "/dashboard/admin/publicidade": "megaphone", "/dashboard/admin/monetizacao/creditos": "coins", "/dashboard/admin/repositorio": "book",
  "/dashboard/admin/categorias": "list", "/dashboard/admin/catalogo": "tag", "/dashboard/admin/monetizacao/recorrentes": "repeat",
  "/dashboard/admin/monetizacao/documentos": "letter", "/dashboard/admin/monetizacao": "wallet", "/dashboard/admin/parceiros": "handshake",
  "/dashboard/admin/parceiros/gestao": "handshake", "/dashboard/admin/parceiros/controlo": "shield", "/dashboard/admin/parceiros/reconciliacao": "scale",
  "/dashboard/admin/usuarios": "people", "/dashboard/admin/configuracoes/mpesa": "phone", "/dashboard/admin/notificacoes": "bell",
  "/dashboard/admin/notificacoes-falhadas": "alert", "/dashboard/admin/armazenamento": "storage", "/dashboard/admin/design-system": "layout",
};

export function NavIcon({ name, href }: { name?: NavIconName; href?: string }) {
  return <svg className="nav-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false"><path d={icons[name ?? iconByHref[href ?? ""] ?? "list"]} /></svg>;
}
