import { screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { renderWithProviders } from "../../../test/renderWithProviders.js";
import AppleWalletCalloutModal from "./Modal.js";

const api = vi.hoisted(() => ({
  createAPIKey: vi.fn(),
}));

vi.mock("../../../connectRPC/connect.js", () => ({
  apiKeyClient: api,
}));

describe("AppleWalletCalloutModal", () => {
  beforeEach(() => {
    vi.resetAllMocks();
    api.createAPIKey.mockResolvedValue({
      apiKey: { id: "key-1", name: "Carson's iPhone" },
      token: "opf_live_secret_123",
    });
  });

  it("does not render when closed", () => {
    renderWithProviders(<AppleWalletCalloutModal open={false} onClose={vi.fn()} />);

    expect(
      screen.queryByRole("heading", { name: "Apple Card, Cash or Savings" }),
    ).not.toBeInTheDocument();
  });

  it("renders the setup steps and derived /api address", () => {
    renderWithProviders(<AppleWalletCalloutModal open onClose={vi.fn()} />);

    expect(
      screen.getByRole("heading", { name: "Apple Card, Cash or Savings" }),
    ).toBeInTheDocument();
    expect(
      screen.getByText(/Apple Wallet accounts are added/),
    ).toBeInTheDocument();
    expect(screen.getByText(/TestFlight/)).toBeInTheDocument();
    expect(screen.getByText(/Paste an API key/)).toBeInTheDocument();
    expect(screen.getByText(/Grant Wallet access/)).toBeInTheDocument();
    expect(screen.getByText(/Add to Budget/)).toBeInTheDocument();
    expect(
      screen.getByText(`${window.location.origin}/api`),
    ).toBeInTheDocument();
  });

  it("copies the /api address when Copy is clicked", async () => {
    const user = userEvent.setup();
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText },
      configurable: true,
    });

    renderWithProviders(<AppleWalletCalloutModal open onClose={vi.fn()} />);

    await user.click(screen.getByRole("button", { name: "Copy" }));

    expect(writeText).toHaveBeenCalledWith(`${window.location.origin}/api`);
    expect(
      await screen.findByRole("button", { name: "Copied" }),
    ).toBeInTheDocument();
  });

  it("generates an API key inline and allows copying the token once", async () => {
    const user = userEvent.setup();
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText },
      configurable: true,
    });

    renderWithProviders(<AppleWalletCalloutModal open onClose={vi.fn()} />);

    const generateButton = screen.getByRole("button", { name: "Generate key" });
    expect(generateButton).toBeDisabled();

    await user.type(
      screen.getByRole("textbox", { name: "API key name" }),
      "  Carson's iPhone  ",
    );
    expect(generateButton).toBeEnabled();

    await user.click(generateButton);

    await waitFor(() =>
      expect(api.createAPIKey).toHaveBeenCalledWith({
        name: "Carson's iPhone",
      }),
    );
    expect(await screen.findByText("opf_live_secret_123")).toBeInTheDocument();
    expect(
      screen.getByText(/won't be shown again/i),
    ).toBeInTheDocument();

    await user.click(screen.getByRole("button", { name: "Copy key" }));
    expect(writeText).toHaveBeenCalledWith("opf_live_secret_123");
  });
});
