/** Types that can be chosen for a publication, in the order shown in forms and filters. */
export const opportunityTypeLabels = {
  FUNDING: "Financiamento",
  PROGRAM: "Desenvolvimento empresarial",
  YOUTH_INITIATIVE: "Iniciativa juvenil",
  TRAINING: "Formação e capacitação",
  ENTREPRENEUR_SUPPORT: "Apoio a empreendedores",
  EXPORT_INTERNATIONAL: "Exportação e internacionalização",
  AWARD_SCHOLARSHIP: "Bolsa / Prémio",
  PARTNERSHIP: "Parceria / Cooperação",
  EXPRESSION_OF_INTEREST: "Manifestação de interesse",
  INNOVATION_TECH: "Inovação e tecnologia",
} as const;

export type OpportunityType = keyof typeof opportunityTypeLabels;
export const opportunityTypes = Object.keys(opportunityTypeLabels) as OpportunityType[];

/** Retired types: kept readable on existing records, never offered for a new publication. */
const legacyTypeLabels: Record<string, string> = {
  CALL: "Chamada · publicação anterior",
  TENDER: "Publicação anterior",
  CONTEST: "Publicação anterior",
  EVENT: "Evento · publicação anterior",
  BUSINESS: "Negócio · publicação anterior",
  OTHER: "Publicação anterior",
};

const typeIcons: Record<string, string> = {
  FUNDING: "◈", PROGRAM: "↗", YOUTH_INITIATIVE: "✦", TRAINING: "◇", ENTREPRENEUR_SUPPORT: "⌘",
  EXPORT_INTERNATIONAL: "↗", AWARD_SCHOLARSHIP: "✦", PARTNERSHIP: "⌘", EXPRESSION_OF_INTEREST: "◎",
  INNOVATION_TECH: "✧", CALL: "↗", EVENT: "◷", BUSINESS: "◆",
};

export const allOpportunityTypeLabels: Record<string, string> = { ...opportunityTypeLabels, ...legacyTypeLabels };

export function isPublishableOpportunityType(value: string): value is OpportunityType {
  return Object.hasOwn(opportunityTypeLabels, value);
}

/** An existing record may keep its retired type; it can only be changed to a current one. */
export function canSaveOpportunityType(next: string, current: string): boolean {
  return isPublishableOpportunityType(next) || (next === current && Object.hasOwn(legacyTypeLabels, next));
}

export function opportunityTypeLabel(value: string): string {
  return Object.hasOwn(allOpportunityTypeLabels, value) ? allOpportunityTypeLabels[value] : "Oportunidade";
}

export function opportunityTypeIcon(value: string): string {
  return typeIcons[value] ?? "•";
}

export const applicationStatusLabels: Record<string, string> = {
  SUBMITTED: "Submetida",
  UNDER_REVIEW: "Em análise",
  SHORTLISTED: "Pré-seleccionada",
  ACCEPTED: "Aceite",
  REJECTED: "Não seleccionada",
  WITHDRAWN: "Retirada",
};
