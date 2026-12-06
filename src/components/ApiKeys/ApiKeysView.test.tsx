import { timestampFromDate } from "@bufbuild/protobuf/wkt";
import { screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { renderWithProviders } from "../../test/renderWithProviders.js";
import ApiKeysView from "./ApiKeysView.js";

const api = vi.hoisted(() => ({
  listAPIKeys: vi.fn(),
  createAPIKey: vi.fn(),
  revokeAPIKey: vi.fn(),
}));

vi.mock("../../connectRPC/connect.js", () => ({
  apiKeyClient: api,
}));

describe("ApiKeysView", () => {
  beforeEach(() => {
    vi.resetAllMocks();
    api.listAPIKeys.mockResolvedValue({ apiKeys: [] });
    api.createAPIKey.mockResolvedValue({
      apiKey: { id: "k2", name: "Carson's iPhone" },
      token: "opf_secret_abc",
    });
    api.revokeAPIKey.mockResolvedValue({});
  });

  it("lists active and revoked API keys", async () => {
    api.listAPIKeys.mockResolvedValue({
      apiKeys: [
        {
          id: "k1",
          name: "Phone 1",
          createdAt: timestampFromDate(new Date("2026-12-01T00:00:00Z")),
        },
        {
          id: "k2",
          name: "Old Phone",
          createdAt: timestampFromDate(new Date("2026-11-01T00:00:00Z")),
          revokedAt: timestampFromDate(new Date("2026-11-15T00:00:00Z")),
        },
      ],
    });

    renderWithProviders(<ApiKeysView />);

    expect(await screen.findByText("Phone 1")).toBeInTheDocument();
    expect(screen.getByText("Old Phone")).toBeInTheDocument();
    expect(screen.getByText("Active")).toBeInTheDocument();
    expect(screen.getByText("Revoked")).toBeInTheDocument();
    expect(screen.getAllByRole("button", { name: "Revoke" })).toHaveLength(1);
  });

  it("creates an API key and shows the token once", async () => {
    const user = userEvent.setup();
    renderWithProviders(<ApiKeysView />);

    await screen.findByText("No API keys yet.");

    await user.type(
      screen.getByRole("textbox", { name: "Key name" }),
      "Carson's iPhone",
    );
    await user.click(screen.getByRole("button", { name: "Create key" }));

    await waitFor(() =>
      expect(api.createAPIKey).toHaveBeenCalledWith({
        name: "Carson's iPhone",
      }),
    );
    expect(await screen.findByText("opf_secret_abc")).toBeInTheDocument();
    expect(screen.getByText(/won't be shown again/i)).toBeInTheDocument();
  });

  it("revokes an active key after confirmation", async () => {
    const user = userEvent.setup({ pointerEventsCheck: 0 });
    api.listAPIKeys.mockResolvedValue({
      apiKeys: [{ id: "k1", name: "Phone 1" }],
    });

    renderWithProviders(<ApiKeysView />);

    await user.click(await screen.findByRole("button", { name: "Revoke" }));
    expect(
      screen.getByRole("heading", { name: "Revoke API key" }),
    ).toBeInTheDocument();

    const confirmButtons = screen.getAllByRole("button", { name: "Revoke" });
    await user.click(confirmButtons[confirmButtons.length - 1]);

    await waitFor(() =>
      expect(api.revokeAPIKey).toHaveBeenCalledWith({ id: "k1" }),
    );
  });
});
