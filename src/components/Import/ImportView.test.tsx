import { screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it } from "vitest";
import { renderWithProviders } from "../../test/renderWithProviders.js";
import ImportView from "./ImportView.js";
import { useImportSandboxStore } from "./mock/useImportSandboxStore.js";

describe("ImportView wizard", () => {
  beforeEach(() => {
    useImportSandboxStore.getState().resetSandbox();
  });

  it("walks through all 5 steps using the multi-account sample preset, commits, and rolls back", async () => {
    const user = userEvent.setup();
    renderWithProviders(<ImportView />, { route: "/import" });

    expect(
      screen.getByRole("heading", { name: "Import transactions" }),
    ).toBeInTheDocument();

    // Step 1: load first sample preset
    const loadButtons = screen.getAllByRole("button", { name: "Load sample" });
    await user.click(loadButtons[0]);
    expect(screen.getByText("multi-account-export.csv")).toBeInTheDocument();

    await user.click(
      screen.getByRole("button", { name: "Continue to map accounts" }),
    );

    // Step 2: create a new manual account inline for the unmapped Legacy Savings account
    const newAccountButtons = screen.getAllByRole("button", {
      name: "New account",
    });
    await user.click(newAccountButtons[newAccountButtons.length - 1]);
    await user.click(
      screen.getByRole("button", { name: "Create and select account" }),
    );

    await user.click(
      screen.getByRole("button", { name: "Continue to map categories" }),
    );

    // Step 3: proceed to Step 4 Review & Cutoff
    await user.click(
      screen.getByRole("button", { name: "Preview matches & cutoff" }),
    );

    // Verify Apple Card tab exists and shows split group / inverted polarity when selected
    await user.click(screen.getByRole("tab", { name: /Apple Card/i }));
    expect(
      screen.getByText(/Signs inverted \(expenses positive in CSV\)/i),
    ).toBeInTheDocument();
    expect(screen.getByText(/Split group \(2 → 1\)/i)).toBeInTheDocument();

    // Step 5: summary & commit
    await user.click(
      screen.getByRole("button", { name: "Continue to summary & commit" }),
    );
    await user.click(
      screen.getByRole("button", { name: /Import transactions/i }),
    );

    expect(screen.getByText("Import complete")).toBeInTheDocument();

    // Undo the committed batch
    await user.click(
      screen.getByRole("button", { name: "Undo this import" }),
    );
    await user.click(screen.getByRole("button", { name: "Confirm undo" }));
    expect(screen.getByText("Import rolled back")).toBeInTheDocument();
  });
});
