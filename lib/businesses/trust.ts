export const trustKinds = {
  VERIFIED: {
    label: "Empresa verificada", request: "Verificação empresarial",
    description: "A equipa confirma a documentação legal da empresa. O perfil público passa a mostrar «Empresa verificada».",
  },
  CERTIFIED: {
    label: "Empresa certificada", request: "Certificação empresarial",
    description: "Além da documentação legal, a equipa confere certificações de mercado válidas, como as normas ISO. Dá acesso a cartas de recomendação e ao Perfil de Capacidade.",
  },
  DOSSIER: {
    label: "Dossier de concurso", request: "Dossier de concurso",
    description: "A equipa organiza o dossier da empresa para um concurso concreto. Disponível para empresas verificadas ou certificadas, com um pedido por concurso.",
  },
} as const;

export type TrustKind = keyof typeof trustKinds;
export const isTrustKind = (value: string): value is TrustKind => Object.hasOwn(trustKinds, value);

export const trustStatuses: Record<string, { label: string; tone?: "success" | "warning" | "danger" }> = {
  AWAITING_PAYMENT: { label: "A aguardar pagamento", tone: "warning" },
  DOCUMENTS_PENDING: { label: "A aguardar documentos da empresa", tone: "warning" },
  UNDER_REVIEW: { label: "Em análise" },
  IN_PREPARATION: { label: "Em preparação" },
  IN_REVIEW: { label: "Em revisão final" },
  APPROVED: { label: "Aprovado", tone: "success" },
  DELIVERED: { label: "Entregue", tone: "success" },
  REJECTED: { label: "Não aprovado", tone: "danger" },
  CANCELLED: { label: "Cancelado" },
};
export const closedTrustStatuses = ["APPROVED", "DELIVERED", "REJECTED", "CANCELLED"];

/** Next decisions a reviewer can take, mirroring admin_decide_business_trust_request. */
export const trustDecisions: Record<string, readonly { action: string; label: string; confirm?: boolean }[]> = {
  UNDER_REVIEW: [{ action: "APPROVE", label: "Aprovar" }, { action: "REQUEST_DOCUMENTS", label: "Pedir mais documentos" }, { action: "REJECT", label: "Não aprovar" }],
  IN_PREPARATION: [{ action: "REVIEW", label: "Passar a revisão final" }, { action: "REQUEST_DOCUMENTS", label: "Pedir mais documentos" }],
  IN_REVIEW: [{ action: "DELIVER", label: "Entregar à empresa" }, { action: "PREPARE", label: "Voltar à preparação" }],
};

/** Public labels. "owner" has no public label on purpose and must never be shown. */
export const publicTagLabels: Record<string, string> = {
  verified: "Empresa verificada", certified: "Empresa certificada", partner: "Parceiro", sponsor: "Patrocinador",
};
export const publicTagKeys = Object.keys(publicTagLabels);
export const adminTagLabels: Record<string, string> = { ...publicTagLabels, owner: "Grupo proprietário (interno)" };
export const tagStatusLabels: Record<string, string> = { active: "Activa", suspended: "Suspensa", revoked: "Revogada" };

export const isTagActive = (tag: { status: string; expires_at: string | null }, now = Date.now()) =>
  tag.status === "active" && (!tag.expires_at || new Date(tag.expires_at).getTime() > now);

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
export const isUuid = (value: unknown): value is string => typeof value === "string" && uuid.test(value);

export const MAX_TRUST_FILE_BYTES = 20 * 1024 * 1024;
export const trustFileAccept = ".pdf,.jpg,.jpeg,.png,.doc,.docx,.xls,.xlsx,.zip";

/** Storage path accepted by can_use_business_trust_file: company files at the root, deliverables in "entregas". */
export function trustFilePath(businessId: string, fileName: string, deliverable: boolean, id: string): string {
  const safe = fileName.normalize("NFD").replace(/\p{M}/gu, "").replace(/[^a-zA-Z0-9._-]+/g, "-").replace(/^[-.]+/, "").slice(-120) || "documento";
  return `${businessId}/${deliverable ? "entregas/" : ""}${id}-${safe}`;
}

export const dateLabel = (value: string | null, withTime = false) => {
  if (!value) return "—";
  // A plain date has no time zone; anchoring it at noon keeps the calendar day.
  const date = new Date(/^\d{4}-\d{2}-\d{2}$/.test(value) ? value + "T12:00:00Z" : value);
  return Number.isNaN(date.getTime()) ? "—" : date.toLocaleString("pt-MZ", { dateStyle: "medium", ...(withTime ? { timeStyle: "short" as const } : {}), timeZone: "Africa/Maputo" });
};

export const priceLabel = (value: number | string | null) =>
  value === null ? "Sob consulta" : `${Number(value).toLocaleString("pt-MZ", { minimumFractionDigits: 2, maximumFractionDigits: 2, useGrouping: "always" })} MZN`;

const errors: [string, string][] = [
  ["TRUST_SERVICE_NOT_AVAILABLE", "Este serviço ainda não está disponível para pedidos."],
  ["TRUST_STATUS_REQUIRED", "O dossier de concurso exige que a empresa esteja verificada ou certificada."],
  ["INVALID_TENDER", "Verifique o concurso, a entidade, o prazo (a partir de hoje) e o âmbito (mínimo 10 caracteres)."],
  ["TRUST_REQUEST_NOT_CANCELLABLE", "Este pedido já tem um pagamento associado e não pode ser cancelado aqui. Contacte o suporte."],
  ["TRUST_REQUEST_NOT_EDITABLE", "O pedido mudou de estado e já não aceita esta alteração."],
  ["INVALID_TRUST_DOCUMENT", "O documento não foi aceite. Verifique o ficheiro e, nas certificações, a entidade, a referência, o âmbito e as datas."],
  ["TRUST_DOCUMENTS_REQUIRED", "Junte pelo menos um documento antes de enviar."],
  ["CERTIFICATE_REQUIRED", "Junte pelo menos um certificado válido, com a entidade emissora, a referência, o âmbito e as datas."],
  ["CHECKLIST_INCOMPLETE", "Faltam documentos da lista. Junte-os ou explique na nota porque não os envia (mínimo 10 caracteres)."],
  ["CONFIGURATION_NOT_FREE", "Este serviço não está incluído sem custo para a empresa escolhida."],
  ["INVALID_SERVICE_NOTES", "Descreva o que precisa de configurar (mínimo 10 caracteres)."],
  ["SELF_REVIEW_NOT_ALLOWED", "Não pode decidir pedidos de uma empresa que representa. Peça a outro responsável."],
  ["TRUST_PAYMENT_REQUIRED", "O pedido não tem um pagamento confirmado."],
  ["INVALID_TRUST_TRANSITION", "O pedido mudou de estado. Actualize a página."],
  ["DELIVERABLE_REQUIRED", "Carregue primeiro o dossier preparado."],
  ["INVALID_TRUST_DECISION", "Indique uma justificação (mínimo 8 caracteres) e uma validade futura."],
  ["TRUST_SERVICE_NOT_ELIGIBLE", "Escolha um serviço de pagamento único, com preço, que não seja de configuração."],
  ["INVALID_TRUST_SETTING", "Verifique a lista de documentos, a validade e a justificação (mínimo 8 caracteres)."],
  ["INVALID_TRUST_ITEM", "Verifique o nome do documento."],
  ["FORBIDDEN", "Não tem autorização para esta operação."],
];
export const trustErrorCode = (message: string) => errors.find(([code]) => message.includes(code))?.[0] ?? "ERROR";
export const trustErrorMessage = (code: string) => errors.find(([key]) => key === code)?.[1] ?? "Não foi possível concluir a operação. Actualize a página e tente novamente.";
