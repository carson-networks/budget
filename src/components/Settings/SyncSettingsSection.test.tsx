import { screen, waitFor, within } from "@testing-library/react";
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
  enabled: false,
  intervalMinutes: 360,
  timeoutMinutes: 5,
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

  it("renders stored values and keeps minute inputs editable when automatic sync is off", () => {
    renderSection({ enabled: false, intervalMinutes: 240, timeoutMinutes: 10 });

    const toggle = screen.getByRole("switch", { name: "Sync automatically" });
    const interval = screen.getByRole("textbox", {
      name: "How often (minutes)",
    });
    const timeout = screen.getByRole("textbox", {
      name: "Stop a sync after (minutes)",
    });

    expect(toggle).not.toBeChecked();
    expect(interval).toHaveValue("240");
    expect(interval).toBeEnabled();
    expect(timeout).toHaveValue("10");
    expect(timeout).toBeEnabled();
  });

  it("submits updated sync settings when Save is clicked with valid values", async () => {
    const user = userEvent.setup();
    renderSection();

    await user.click(
      screen.getByRole("switch", { name: "Sync automatically" }),
    );
    await replaceInput(user, "How often (minutes)", "120");
    await replaceInput(user, "Stop a sync after (minutes)", "15");
    await user.click(screen.getByRole("button", { name: "Save" }));

    await waitFor(() =>
      expect(api.updateInstanceSettings).toHaveBeenCalledWith({
        namespace: {
          case: "sync",
          value: {
            enabled: true,
            intervalMinutes: 120,
            timeoutMinutes: 15,
          },
        },
      }),
    );
  });

  it("shows a loading state on the Save button while the save request is pending", async () => {
    const user = userEvent.setup();
    api.updateInstanceSettings.mockReturnValue(new Promise(() => {}));
    renderSection();

    await user.click(screen.getByRole("button", { name: "Save" }));

    const saveButton = screen.getByRole("button", { name: "Save" });
    await waitFor(() =>
      expect(saveButton).toHaveAttribute("data-loading", "true"),
    );
  });

  it("rejects an interval below 60 minutes without calling the RPC", async () => {
    const user = userEvent.setup();
    renderSection();

    await replaceInput(user, "How often (minutes)", "30");
    await user.click(screen.getByRole("button", { name: "Save" }));

    expect(
      screen.getByText("Enter a whole number of at least 60 minutes"),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("textbox", { name: "How often (minutes)" }),
    ).toHaveAttribute("aria-invalid", "true");
    expect(api.updateInstanceSettings).not.toHaveBeenCalled();
  });

  it("rejects a timeout of 0 minutes without calling the RPC", async () => {
    const user = userEvent.setup();
    renderSection();

    await replaceInput(user, "Stop a sync after (minutes)", "0");
    await user.click(screen.getByRole("button", { name: "Save" }));

    expect(
      screen.getByText("Enter a whole number between 1 and 60 minutes"),
    ).toBeInTheDocument();
    expect(api.updateInstanceSettings).not.toHaveBeenCalled();
  });

  it("rejects a timeout above 60 minutes without calling the RPC", async () => {
    const user = userEvent.setup();
    renderSection();

    await replaceInput(user, "Stop a sync after (minutes)", "61");
    await user.click(screen.getByRole("button", { name: "Save" }));

    expect(
      screen.getByText("Enter a whole number between 1 and 60 minutes"),
    ).toBeInTheDocument();
    expect(api.updateInstanceSettings).not.toHaveBeenCalled();
  });

  it("rejects a timeout greater than or equal to the interval without calling the RPC", async () => {
    const user = userEvent.setup();
    renderSection();

    await replaceInput(user, "How often (minutes)", "60");
    await replaceInput(user, "Stop a sync after (minutes)", "60");
    await user.click(screen.getByRole("button", { name: "Save" }));

    expect(
      screen.getByText("Must be less than the sync interval"),
    ).toBeInTheDocument();
    expect(api.updateInstanceSettings).not.toHaveBeenCalled();
  });

  it("shows a dismissible error alert when saving fails", async () => {
    const user = userEvent.setup();
    api.updateInstanceSettings.mockRejectedValue(new Error("network down"));
    renderSection();

    await user.click(screen.getByRole("button", { name: "Save" }));

    const alert = await screen.findByRole("alert");
    expect(within(alert).getByText("Could not save sync settings")).toBeVisible();
    expect(within(alert).getByText("network down")).toBeVisible();

    await user.click(within(alert).getByRole("button"));
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
  });
});
