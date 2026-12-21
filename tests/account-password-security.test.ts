import { beforeEach, describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  createClient: vi.fn(),
  updateUser: vi.fn(),
  checkPasswordExposure: vi.fn(),
}));

vi.mock("@/lib/supabase/server", () => ({ createClient: mocks.createClient }));
vi.mock("@/lib/security/password-breach", () => ({
  checkPasswordExposure: mocks.checkPasswordExposure,
  PASSWORD_CHECK_UNAVAILABLE_MESSAGE: "password check unavailable",
  PASSWORD_COMPROMISED_MESSAGE: "password compromised",
}));
vi.mock("next/navigation", () => ({ redirect: vi.fn() }));
vi.mock("next/cache", () => ({ revalidatePath: vi.fn() }));

import { updatePassword } from "@/lib/account/actions";

function form() {
  const data = new FormData();
  data.set("password", "StrongPass123!");
  data.set("confirmPassword", "StrongPass123!");
  return data;
}

describe("account password change breach protection", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.createClient.mockResolvedValue({
      auth: {
        getUser: vi.fn().mockResolvedValue({ data: { user: { id: "user-1" } } }),
        updateUser: mocks.updateUser,
      },
      from: vi.fn(() => ({
        select: vi.fn(() => ({
          eq: vi.fn(() => ({
            maybeSingle: vi.fn().mockResolvedValue({
              data: { account_status: "ACTIVE" },
              error: null,
            }),
          })),
        })),
      })),
    });
    mocks.updateUser.mockResolvedValue({ error: null });
  });

  it("rejects a compromised password without updating the account", async () => {
    mocks.checkPasswordExposure.mockResolvedValue({ status: "compromised", occurrences: 42 });
    await expect(updatePassword({}, form())).resolves.toEqual({
      error: "password compromised",
    });
    expect(mocks.updateUser).not.toHaveBeenCalled();
  });

  it("fails closed when the breach provider is unavailable", async () => {
    mocks.checkPasswordExposure.mockResolvedValue({ status: "unavailable" });
    await expect(updatePassword({}, form())).resolves.toEqual({
      error: "password check unavailable",
    });
    expect(mocks.updateUser).not.toHaveBeenCalled();
  });

  it("updates the password only after the exposure check passes", async () => {
    mocks.checkPasswordExposure.mockResolvedValue({ status: "safe" });
    await expect(updatePassword({}, form())).resolves.toEqual({
      success: "Password actualizada com sucesso.",
    });
    expect(mocks.updateUser).toHaveBeenCalledWith({ password: "StrongPass123!" });
  });
});
