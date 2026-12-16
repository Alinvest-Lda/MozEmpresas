import { describe, expect, it } from "vitest";
import { formatElapsedHours, getSupportFirstResponseMetrics } from "@/lib/support/sla";

describe("support first-response SLA metrics", () => {
  it("measures the first backoffice reply, not later replies", () => {
    const metrics = getSupportFirstResponseMetrics({
      createdAt: "2026-12-16T08:00:00.000Z",
      messages: [
        { sender_role: "USER", created_at: "2026-12-16T08:10:00.000Z" },
        { sender_role: "BACKOFFICE", created_at: "2026-12-16T09:30:00.000Z" },
        { sender_role: "BACKOFFICE", created_at: "2026-12-16T10:00:00.000Z" },
      ],
    });
    expect(metrics.completed).toBe(true);
    expect(metrics.status).toBe("responded");
    expect(metrics.responseHours).toBe(1.5);
    expect(metrics.elapsedHours).toBe(1.5);
  });

  it("measures elapsed time while awaiting a first response", () => {
    const metrics = getSupportFirstResponseMetrics({
      createdAt: "2026-12-16T08:00:00.000Z",
      messages: [{ sender_role: "USER", created_at: "2026-12-16T08:15:00.000Z" }],
      now: Date.parse("2026-12-16T11:00:00.000Z"),
    });
    expect(metrics.completed).toBe(false);
    expect(metrics.status).toBe("awaiting");
    expect(metrics.responseHours).toBeNull();
    expect(metrics.elapsedHours).toBe(3);
  });

  it("ignores malformed message timestamps and clamps negative durations", () => {
    const malformed = getSupportFirstResponseMetrics({
      createdAt: "invalid",
      messages: [{ sender_role: "BACKOFFICE", created_at: "invalid" }],
      now: Date.parse("2026-12-16T11:00:00.000Z"),
    });
    expect(malformed.completed).toBe(false);
    expect(malformed.elapsedHours).toBe(0);
    expect(malformed.responseHours).toBeNull();

    const futureReply = getSupportFirstResponseMetrics({
      createdAt: "2026-12-16T12:00:00.000Z",
      messages: [{ sender_role: "BACKOFFICE", created_at: "2026-12-16T11:00:00.000Z" }],
    });
    expect(futureReply.responseHours).toBe(0);
  });
});

describe("support elapsed-time formatting", () => {
  it.each([
    [0, "0 min"],
    [0.01, "1 min"],
    [0.5, "30 min"],
    [1.1, "2 h"],
    [24, "1 d"],
    [25, "1 d 1 h"],
    [48, "2 d"],
  ])("formats %s hours as %s", (hours, expected) => {
    expect(formatElapsedHours(hours)).toBe(expected);
  });
});
