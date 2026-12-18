type DecisionPayload = {
  visitorKey: string;
  surface: string;
  slot: string;
  context: Record<string, string>;
  interests: string[];
};

const pendingDecisions = new Map<string, Promise<unknown>>();

/**
 * Coalesces concurrent requests for the same visitor and placement.
 * The API records an impression as part of the decision request, so sharing
 * an in-flight request prevents Strict Mode and duplicate mounts from
 * counting the same placement more than once.
 */
export function requestAdDecision<T>(payload: DecisionPayload): Promise<T | null> {
  const key = JSON.stringify(payload);
  const existing = pendingDecisions.get(key);
  if (existing) return existing as Promise<T | null>;

  let request: Promise<unknown>;
  request = fetch("/api/ads/decision", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  })
    .then((response) => (response.ok ? response.json() : null))
    .then((value) => value?.ad ?? null)
    .catch(() => null)
    .finally(() => {
      if (pendingDecisions.get(key) === request) pendingDecisions.delete(key);
    });

  pendingDecisions.set(key, request);
  return request as Promise<T | null>;
}
