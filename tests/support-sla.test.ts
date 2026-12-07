import { describe, expect, it } from "vitest";
import { formatElapsedHours, getSupportFirstResponseMetrics } from "@/lib/support/sla";

describe("support first-response metrics", () => {
  it("reports elapsed waiting time without inventing a target", () => {
    const metrics = getSupportFirstResponseMetrics({
      createdAt: "2026-12-04T08:00:00.000Z",
      messages: [{ sender_role: "USER", created_at: "2026-12-04T08:30:00.000Z" }],
      now: Date.parse("2026-12-04T11:00:00.000Z"),
    });
    expect(metrics.completed).toBe(false);
    expect(metrics.status).toBe("awaiting");
    expect(metrics.elapsedHours).toBe(3);
    expect(metrics.responseHours).toBeNull();
  });

  it("uses the earliest backoffice reply and ignores user messages", () => {
    const metrics = getSupportFirstResponseMetrics({
      createdAt: "2026-12-04T08:00:00.000Z",
      messages: [
        { sender_role: "USER", created_at: "2026-12-04T08:05:00.000Z" },
        { sender_role: "BACKOFFICE", created_at: "2026-12-04T10:00:00.000Z" },
        { sender_role: "BACKOFFICE", created_at: "2026-12-04T09:15:00.000Z" },
      ],
    });
    expect(metrics.completed).toBe(true);
    expect(metrics.status).toBe("responded");
    expect(metrics.responseHours).toBe(1.25);
  });

  it("formats elapsed time consistently", () => {
    expect(formatElapsedHours(0)).toBe("0 min");
    expect(formatElapsedHours(0.25)).toBe("15 min");
    expect(formatElapsedHours(2.1)).toBe("3 h");
    expect(formatElapsedHours(49)).toBe("2 d 1 h");
  });
});
