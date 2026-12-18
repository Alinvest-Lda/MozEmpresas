import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

describe("marketplace listing lifecycle boundary", () => {
  const actions = readFileSync("lib/commerce/actions.ts", "utf8");
  const dashboard = readFileSync("app/dashboard/marketplace/[id]/page.tsx", "utf8");
  const migration = readFileSync(
    "supabase/migrations/20261218050000_f375_atomic_listing_lifecycle.sql",
    "utf8",
  );

  it("routes direct status changes through the atomic database function", () => {
    const statusAction = actions.slice(
      actions.indexOf("export async function updateListingStatus"),
      actions.indexOf("export async function deleteListingAttachment"),
    );
    expect(statusAction).toContain('rpc("owner_change_listing_status_f375"');
    expect(statusAction).not.toContain('.from("listings")\n    .update({ status');
  });

  it("keeps content edits separate from the lifecycle status transition", () => {
    const updateAction = actions.slice(
      actions.indexOf("export async function updateListing("),
      actions.indexOf("export async function updateListingStatus"),
    );
    expect(updateAction).not.toContain('formData.get("status")');
    expect(updateAction).not.toContain('owner_change_listing_status_f375');
    expect(updateAction).not.toMatch(/update\(\{[\s\S]{0,220}?status, slug/);
  });

  it("archives rather than hard-deleting listings and their moderation history", () => {
    const archiveAction = actions.slice(
      actions.indexOf("export async function deleteListing("),
      actions.indexOf("export async function saveBuyerInterest"),
    );
    expect(archiveAction).toContain('p_new_status: "ARCHIVED"');
    expect(archiveAction).not.toContain('.delete()');
    expect(archiveAction).not.toContain('storage.from("listing-media").remove');
  });

  it("preserves audit history and makes archived listings read-only in the dashboard", () => {
    expect(dashboard).toContain('from("listing_moderation_events")');
    expect(dashboard).toContain("Histórico de estados");
    expect(dashboard).toContain('listing.status === "ARCHIVED"');
    expect(dashboard).toContain("O conteúdo, os anexos e o histórico foram preservados");
  });

  it("creates and publishes listings only after attachment metadata is complete", () => {
    const createAction = actions.slice(
      actions.indexOf("export async function createListing"),
      actions.indexOf("export async function createOrder"),
    );
    expect(createAction).toContain('from("listing_attachments").delete()');
    expect(createAction).toContain('rpc("owner_change_listing_status_f375"');
    expect(createAction).not.toMatch(/from\\("listings"\\)[\\s\\S]{0,180}update\\(\\{ status: "PUBLISHED"/);
  });

  it("keeps listing attachment records consistent when storage or metadata operations fail", () => {
    const deleteAction = actions.slice(
      actions.indexOf("export async function deleteListingAttachment"),
      actions.indexOf("export async function deleteListing("),
    );
    expect(deleteAction).toContain('download(attachment.storage_path)');
    expect(deleteAction).toContain('contentType: attachment.mime_type');
    expect(deleteAction).toContain('attachment-recovery-error');
    expect(deleteAction).toContain('listing?.owner_id === userId');
  });

  it("locks rows and checks active business management at the database boundary", () => {
    expect(migration).toContain("for update");
    expect(migration).toContain("b.archived_at is null");
    expect(migration).toContain("bm.role in ('owner','admin','operator')");
    expect(migration).toContain("INVALID_LISTING_STATUS_TRANSITION");
    expect(migration).toContain("from public, anon, service_role");
    expect(migration).toContain("to authenticated");
  });
});
