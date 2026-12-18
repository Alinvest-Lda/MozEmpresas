import { afterEach, describe, expect, it, vi } from "vitest";
import { requestAdDecision } from "../lib/advertising/client-decision";

describe("public advertising decision request", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("coalesces concurrent identical placement requests into one impression request", async () => {
    let resolveResponse!: (value: { ok: boolean; json: () => Promise<unknown> }) => void;
    const fetchMock = vi.fn(() => new Promise((resolve) => { resolveResponse = resolve; }));
    vi.stubGlobal("fetch", fetchMock);
    const payload = {
      visitorKey: "visitor-key-123456789",
      surface: "DIRECTORY",
      slot: "BILLBOARD",
      context: { query: "logística" },
      interests: ["logística"],
    };

    const first = requestAdDecision<{ campaign_id: string }>(payload);
    const second = requestAdDecision<{ campaign_id: string }>(payload);
    expect(fetchMock).toHaveBeenCalledTimes(1);

    resolveResponse({ ok: true, json: async () => ({ ad: { campaign_id: "campaign-1" } }) });
    await expect(Promise.all([first, second])).resolves.toEqual([
      { campaign_id: "campaign-1" },
      { campaign_id: "campaign-1" },
    ]);
  });

  it("returns no ad when the decision endpoint fails", async () => {
    vi.stubGlobal("fetch", vi.fn().mockRejectedValue(new Error("network unavailable")));
    await expect(requestAdDecision({ visitorKey: "visitor-key-123456789", surface: "HOME", slot: "HERO", context: {}, interests: [] })).resolves.toBeNull();
  });

  it("does not retain a settled request and allows a later page view to request again", async () => {
    const fetchMock = vi.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ ad: null }),
    });
    vi.stubGlobal("fetch", fetchMock);
    const payload = { visitorKey: "visitor-key-123456789", surface: "HOME", slot: "HERO", context: {}, interests: [] };

    await requestAdDecision(payload);
    await requestAdDecision(payload);
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });
});
