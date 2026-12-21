import { screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { renderWithProviders } from "../../test/renderWithProviders.js";
import SettingsView from "./SettingsView.js";

const api = vi.hoisted(() => ({
  getInstanceSettings: vi.fn(),
  updateInstanceSettings: vi.fn(),
}));

vi.mock("../../connectRPC/connect.js", () => ({
  settingsClient: api,
}));

describe("SettingsView", () => {
  beforeEach(() => {
    vi.resetAllMocks();
  });

  it("renders a loading state while instance settings are pending", () => {
    api.getInstanceSettings.mockReturnValue(new Promise(() => {}));

    renderWithProviders(<SettingsView />);

    expect(screen.getByText("Loading…")).toBeInTheDocument();
  });

  it("renders an error alert when loading instance settings fails", async () => {
    api.getInstanceSettings.mockRejectedValue(new Error("server unavailable"));

    renderWithProviders(<SettingsView />);

    expect(await screen.findByRole("alert")).toHaveTextContent(
      "server unavailable",
    );
  });

  it("renders the Settings title, Automatic sync section, and Plaid stored values", async () => {
    api.getInstanceSettings.mockResolvedValue({
      settings: {
        sync: {
          plaid: {
            enabled: true,
            intervalMinutes: 180,
            timeoutMinutes: 12,
          },
        },
      },
    });

    renderWithProviders(<SettingsView />);

    expect(
      await screen.findByRole("heading", { name: "Settings" }),
    ).toBeInTheDocument();
    expect(screen.getByText("Automatic sync")).toBeInTheDocument();
    expect(screen.getByText("Plaid")).toBeInTheDocument();
    expect(
      screen.getByRole("switch", { name: "Sync automatically" }),
    ).toBeChecked();
    expect(
      screen.getByRole("textbox", { name: "How often (minutes)" }),
    ).toHaveValue("180");
    expect(
      screen.getByRole("textbox", { name: "Sync timeout (minutes)" }),
    ).toHaveValue("12");
  });
});
