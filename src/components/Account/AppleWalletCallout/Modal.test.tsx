import { screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import { renderWithProviders } from "../../../test/renderWithProviders.js";
import AppleWalletCalloutModal from "./Modal.js";

describe("AppleWalletCalloutModal", () => {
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
});
