export const PASSWORD = "Ensaio#Local-2026";

export const people = {
  visitorBuyer: { email: "comprador@e2e.test", name: "Compradora Ensaio" },
  seller: { email: "vendedor@e2e.test", name: "Vendedor Ensaio" },
  founder: { email: "fundadora@e2e.test", name: "Fundadora Ensaio" },
  publisher: { email: "publicador@e2e.test", name: "Publicador Ensaio" },
  applicant: { email: "candidata@e2e.test", name: "Candidata Ensaio" },
  superAdmin: { email: "super@e2e.test", name: "Super Ensaio", role: "super_admin" },
  systemAdmin: { email: "sistema@e2e.test", name: "Sistema Ensaio", role: "system_admin" },
  operations: { email: "operacoes@e2e.test", name: "Operações Ensaio", role: "operations_manager" },
  content: { email: "conteudos@e2e.test", name: "Conteúdos Ensaio", role: "content_manager" },
  commercial: { email: "comercial@e2e.test", name: "Comercial Ensaio", role: "commercial_manager" },
  partnerships: { email: "parcerias@e2e.test", name: "Parcerias Ensaio", role: "partnerships_manager" },
  analyst: { email: "analista@e2e.test", name: "Analista Ensaio", role: "intelligence_analyst" },
  auditor: { email: "auditor@e2e.test", name: "Auditor Ensaio", role: "auditor" },
} as const satisfies Record<string, { email: string; name: string; role?: string }>;

export type Person = keyof typeof people;
