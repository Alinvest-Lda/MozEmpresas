/** What a company relation is today. The older sales stages stay readable in the records. */
export const relationStates = { CONTACTED: "Em aberto", WON: "Activa", LOST: "Encerrada" } as const;
export type RelationState = keyof typeof relationStates;

export function isRelationState(value: string): value is RelationState {
  return Object.hasOwn(relationStates, value);
}

export function relationState(status: string): RelationState {
  return isRelationState(status) ? status : "CONTACTED";
}

/** History lines were written with the stored codes. */
export function readableHistory(summary: string) {
  return summary.replace(/\b(NEW|CONTACTED|QUALIFIED|PROPOSAL|WON|LOST)\b/g, (code) => relationStates[relationState(code)]);
}
