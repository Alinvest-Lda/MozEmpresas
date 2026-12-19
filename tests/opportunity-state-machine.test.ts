import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  canTransitionOpportunity,
  canTransitionPartnerApplication,
  opportunityTransitions,
  partnerApplicationTransitions,
} from "../lib/opportunities/state-machine";

describe("opportunity state machine", () => {
  it("allows only transitions exposed by the partner workspace", () => {
    expect(canTransitionOpportunity("DRAFT", "PUBLISHED")).toBe(true);
    expect(canTransitionOpportunity("PUBLISHED", "CLOSED")).toBe(true);
    expect(canTransitionOpportunity("PUBLISHED", "ARCHIVED")).toBe(true);
    expect(canTransitionOpportunity("CLOSED", "PUBLISHED")).toBe(true);
    expect(canTransitionOpportunity("CLOSED", "ARCHIVED")).toBe(true);
    expect(canTransitionOpportunity("ARCHIVED", "DRAFT")).toBe(true);
  });

  it("rejects skipped, repeated, and unknown opportunity transitions", () => {
    expect(canTransitionOpportunity("DRAFT", "CLOSED")).toBe(false);
    expect(canTransitionOpportunity("ARCHIVED", "PUBLISHED")).toBe(false);
    expect(canTransitionOpportunity("PUBLISHED", "PUBLISHED")).toBe(false);
    expect(canTransitionOpportunity("UNKNOWN", "PUBLISHED")).toBe(false);
    expect(canTransitionOpportunity("DRAFT", "UNKNOWN")).toBe(false);
  });

  it("has no accidental self-transitions", () => {
    for (const [from, targets] of Object.entries(opportunityTransitions)) {
      expect(targets).not.toContain(from);
    }
  });
});

describe("partner application state machine", () => {
  it("allows review decisions only from eligible states", () => {
    expect(canTransitionPartnerApplication("SUBMITTED", "UNDER_REVIEW")).toBe(true);
    expect(canTransitionPartnerApplication("UNDER_REVIEW", "SHORTLISTED")).toBe(true);
    expect(canTransitionPartnerApplication("UNDER_REVIEW", "ACCEPTED")).toBe(true);
    expect(canTransitionPartnerApplication("SHORTLISTED", "REJECTED")).toBe(true);
  });

  it("does not allow partners to withdraw or rewrite terminal decisions", () => {
    expect(canTransitionPartnerApplication("SUBMITTED", "WITHDRAWN")).toBe(false);
    expect(canTransitionPartnerApplication("ACCEPTED", "REJECTED")).toBe(false);
    expect(canTransitionPartnerApplication("REJECTED", "ACCEPTED")).toBe(false);
    expect(canTransitionPartnerApplication("WITHDRAWN", "UNDER_REVIEW")).toBe(false);
    expect(canTransitionPartnerApplication("DRAFT", "UNDER_REVIEW")).toBe(false);
  });

  it("has no self-transitions or unlisted destination statuses", () => {
    for (const [from, targets] of Object.entries(partnerApplicationTransitions)) {
      expect(targets).not.toContain(from);
      expect(targets).not.toContain("WITHDRAWN");
      expect(targets).not.toContain("DRAFT");
    }
    expect(canTransitionPartnerApplication("SUBMITTED", "UNKNOWN")).toBe(false);
  });
});

describe("owner opportunity lifecycle boundary", () => {
  const actions = readFileSync("lib/opportunities/actions.ts", "utf8");
  const dashboard = readFileSync("app/dashboard/oportunidades/page.tsx", "utf8");
  const migration = readFileSync(
    "supabase/migrations/20261218040000_f373_atomic_owner_opportunity_lifecycle.sql",
    "utf8",
  );

  it("persists a new opportunity as draft and only publishes after attachments", () => {
    const draftInsert = actions.indexOf('status: "DRAFT"');
    const attachmentSave = actions.indexOf("await savePublicationAttachments");
    const publishRpc = actions.indexOf('rpc("owner_change_opportunity_status_f373"');
    expect(draftInsert).toBeGreaterThan(-1);
    expect(attachmentSave).toBeGreaterThan(draftInsert);
    expect(publishRpc).toBeGreaterThan(attachmentSave);
  });

  it("provides owner-scoped editing without allowing the form to change lifecycle status", () => {
    expect(actions).toContain("export async function updateOpportunity");
    expect(actions).toContain('.is("partner_account_id", null)');
    expect(actions).toContain('.neq("status", "ARCHIVED")');
    expect(dashboard).toContain("action={updateOpportunity}");
  });

  it("provides a recovery path for draft opportunities when attachment persistence fails", () => {
    expect(actions).toContain("export async function completeDraftOpportunity");
    expect(dashboard).toContain("action={completeDraftOpportunity}");
    expect(dashboard).toContain("Concluir e publicar");
  });

  it("routes owner status changes through the database transition boundary", () => {
    expect(actions).toContain('rpc("owner_change_opportunity_status_f373"');
    expect(actions).not.toMatch(/\.from\("opportunities"\)\s*\n\s*\.update\(\{ status/);
  });

  it("locks the opportunity row, scopes ownership and restricts RPC execution", () => {
    expect(migration).toContain("and owner_id = v_actor");
    expect(migration).toContain("and partner_account_id is null");
    expect(migration).toContain("for update");
    expect(migration).toContain("INVALID_OPPORTUNITY_STATUS_TRANSITION");
    expect(migration).toContain("OPPORTUNITY_OUTSIDE_PUBLICATION_WINDOW");
    expect(migration).toContain("from public, anon, service_role");
    expect(migration).toContain("to authenticated");
  });
});
