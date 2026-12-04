export type SupportPriority = "LOW" | "NORMAL" | "MEDIUM" | "HIGH" | "URGENT";

export const SUPPORT_FIRST_RESPONSE_TARGET_HOURS: Record<SupportPriority, number> = {
  URGENT: 4,
  HIGH: 8,
  MEDIUM: 24,
  NORMAL: 48,
  LOW: 72,
};

export function getSupportFirstResponseSla(input: {
  createdAt: string;
  priority: string | null;
  messages: Array<{ sender_role: string; created_at: string }>;
  now?: number;
}) {
  const priority = (input.priority || "NORMAL").toUpperCase() as SupportPriority;
  const targetHours = SUPPORT_FIRST_RESPONSE_TARGET_HOURS[priority] ?? SUPPORT_FIRST_RESPONSE_TARGET_HOURS.NORMAL;
  const createdAt = new Date(input.createdAt).getTime();
  const firstBackofficeReply = input.messages
    .filter((message) => message.sender_role === "BACKOFFICE")
    .map((message) => new Date(message.created_at).getTime())
    .filter(Number.isFinite)
    .sort((a, b) => a - b)[0];
  const deadline = createdAt + targetHours * 60 * 60 * 1000;
  const completed = firstBackofficeReply !== undefined;
  const referenceTime = completed ? firstBackofficeReply : (input.now ?? Date.now());
  const elapsedHours = Math.max(0, (referenceTime - createdAt) / 3_600_000);
  const remainingHours = Math.max(0, (deadline - referenceTime) / 3_600_000);
  const overdueHours = Math.max(0, (referenceTime - deadline) / 3_600_000);

  return {
    targetHours,
    completed,
    elapsedHours,
    remainingHours,
    overdueHours,
    breached: referenceTime > deadline,
    status: completed ? (referenceTime <= deadline ? "met" : "breached") : (referenceTime <= deadline ? "within" : "overdue"),
  } as const;
}

export function formatSlaHours(hours: number): string {
  if (hours < 1) return `${Math.max(1, Math.ceil(hours * 60))} min`;
  if (hours < 24) return `${Math.ceil(hours)} h`;
  const days = Math.floor(hours / 24);
  const remainder = Math.ceil(hours % 24);
  return remainder ? `${days} d ${remainder} h` : `${days} d`;
}
