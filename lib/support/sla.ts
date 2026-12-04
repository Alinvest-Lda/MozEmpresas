export function getSupportFirstResponseMetrics(input: {
  createdAt: string;
  messages: Array<{ sender_role: string; created_at: string }>;
  now?: number;
}) {
  const createdAt = new Date(input.createdAt).getTime();
  const firstBackofficeReply = input.messages
    .filter((message) => message.sender_role === "BACKOFFICE")
    .map((message) => new Date(message.created_at).getTime())
    .filter(Number.isFinite)
    .sort((a, b) => a - b)[0];
  const referenceTime = firstBackofficeReply ?? (input.now ?? Date.now());
  const elapsedHours = Number.isFinite(createdAt)
    ? Math.max(0, (referenceTime - createdAt) / 3_600_000)
    : 0;

  return {
    completed: firstBackofficeReply !== undefined,
    elapsedHours,
    responseHours: firstBackofficeReply === undefined || !Number.isFinite(createdAt)
      ? null
      : Math.max(0, (firstBackofficeReply - createdAt) / 3_600_000),
    status: firstBackofficeReply === undefined ? "awaiting" : "responded",
  } as const;
}

export function formatElapsedHours(hours: number): string {
  if (hours <= 0) return "0 min";
  if (hours < 1) return `${Math.max(1, Math.ceil(hours * 60))} min`;
  if (hours < 24) return `${Math.ceil(hours)} h`;
  const days = Math.floor(hours / 24);
  const remainder = Math.ceil(hours % 24);
  return remainder ? `${days} d ${remainder} h` : `${days} d`;
}
