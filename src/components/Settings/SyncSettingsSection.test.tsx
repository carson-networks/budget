import { screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import type { SyncSettings } from "../../models/index.js";
import { renderWithProviders } from "../../test/renderWithProviders.js";
import { SyncSettingsSection } from "./SyncSettingsSection.js";

const api = vi.hoisted(() => ({
  updateInstanceSettings: vi.fn(),
}));

vi.mock("../../connectRPC/connect.js", () => ({
  settingsClient: api,
}));

const defaultSettings: SyncSettings = {
  plaid: {
    enabled: false,
    intervalMinutes: 360,
    timeoutMinutes: 5,
  },
};

function renderSection(settings: SyncSettings = defaultSettings) {
  return renderWithProviders(<SyncSettingsSection settings={settings} />);
}

async function replaceInput(
  user: ReturnType<typeof userEvent.setup>,
  name: string,
  value: string,
) {
  const input = screen.getByRole("textbox", { name });
  await user.clear(input);
  await user.type(input, value);
}

describe("SyncSettingsSection", () => {
  beforeEach(() => {
    vi.resetAllMocks();
    api.updateInstanceSettings.mockResolvedValue({
      settings: { sync: defaultSettings },
    });
  });

  it("renders the Automatic sync description and Plaid subsection with stored values", () => {
    renderSection({
      plaid: { enabled: true, intervalMinutes: 240, timeoutMinutes: 10 },
    });

    expect(screen.getByText("Automatic sync")).toBeInTheDocument();
    expect(
      screen.getByText(
        "Sync bank accounts on a schedule. Apple Wallet accounts sync from the iPhone app.",
      ),
    ).toBeInTheDocument();
    expect(screen.getByText("Plaid")).toBeInTheDocument();
    expect(
      screen.getByRole("switch", { name: "Sync automatically" }),
    ).toBeChecked();
    expect(
      screen.getByRole("textbox", { name: "How often (minutes)" }),
    ).toHaveValue("240");
    expect(
      screen.getByRole("textbox", { name: "Sync timeout (minutes)" }),
    ).toHaveValue("10");
  });

  it("sends wholesale SyncSettings when saving the Plaid card", async () => {
    const user = userEvent.setup();
    renderSection();

    await user.click(
      screen.getByRole("switch", { name: "Sync automatically" }),
    );
    await replaceInput(user, "How often (minutes)", "120");
    await replaceInput(user, "Sync timeout (minutes)", "15");
    await user.click(screen.getByRole("button", { name: "Save" }));

    await waitFor(() =>
      expect(api.updateInstanceSettings).toHaveBeenCalledWith({
        namespace: {
          case: "sync",
          value: {
            plaid: {
              enabled: true,
              intervalMinutes: 120,
              timeoutMinutes: 15,
            },
          },
        },
      }),
    );
  });
});
