import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import type { SyncSettings } from "../../models/index.js";
import { renderWithProviders } from "../../test/renderWithProviders.js";
import { ProviderSyncCard } from "./ProviderSyncCard.js";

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

function renderCard({
  title = "Plaid",
  description,
  syncSettings = defaultSettings,
}: {
  title?: string;
  description?: string;
  syncSettings?: SyncSettings;
} = {}) {
  return renderWithProviders(
    <ProviderSyncCard
      title={title}
      description={description}
      provider="plaid"
      syncSettings={syncSettings}
    />,
  );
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

describe("ProviderSyncCard", () => {
  beforeEach(() => {
    vi.resetAllMocks();
    api.updateInstanceSettings.mockResolvedValue({
      settings: { sync: defaultSettings },
    });
  });

  it("renders the heading and optional description", () => {
    renderCard({
      title: "Plaid",
      description: "Bank connections managed via Plaid.",
    });

    expect(screen.getByText("Plaid")).toBeInTheDocument();
    expect(
      screen.getByText("Bank connections managed via Plaid."),
    ).toBeInTheDocument();
  });

  it("renders stored values and disables minute inputs when automatic sync is off", async () => {
    const user = userEvent.setup();
    renderCard({
      syncSettings: {
        plaid: { enabled: false, intervalMinutes: 240, timeoutMinutes: 10 },
      },
    });

    const toggle = screen.getByRole("switch", { name: "Sync automatically" });
    const interval = screen.getByRole("textbox", {
      name: "How often (minutes)",
    });
    const timeout = screen.getByRole("textbox", {
      name: "Sync timeout (minutes)",
    });

    expect(toggle).not.toBeChecked();
    expect(interval).toHaveValue("240");
    expect(interval).toBeDisabled();
    expect(timeout).toHaveValue("10");
    expect(timeout).toBeDisabled();

    await user.click(toggle);
    expect(interval).toBeEnabled();
    expect(timeout).toBeEnabled();
  });

  it("enables Save only when there are unsaved changes", async () => {
    const user = userEvent.setup();
    renderCard();

    const saveButton = screen.getByRole("button", { name: "Save" });
    expect(saveButton).toBeDisabled();

    await user.click(
      screen.getByRole("switch", { name: "Sync automatically" }),
    );
    expect(saveButton).toBeEnabled();

    await user.click(
      screen.getByRole("switch", { name: "Sync automatically" }),
    );
    expect(saveButton).toBeDisabled();
  });

  it("submits wholesale sync settings when Save is clicked with valid values", async () => {
    const user = userEvent.setup();
    renderCard();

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

  it("shows a loading state on the Save button while the save request is pending", async () => {
    const user = userEvent.setup();
    api.updateInstanceSettings.mockReturnValue(new Promise(() => {}));
    renderCard();

    await user.click(
      screen.getByRole("switch", { name: "Sync automatically" }),
    );
    await user.click(screen.getByRole("button", { name: "Save" }));

    const saveButton = screen.getByRole("button", { name: "Save" });
    await waitFor(() =>
      expect(saveButton).toHaveAttribute("data-loading", "true"),
    );
  });

  it("rejects an interval below 60 minutes without calling the RPC", async () => {
    const user = userEvent.setup();
    renderCard({
      syncSettings: {
        plaid: { enabled: true, intervalMinutes: 360, timeoutMinutes: 5 },
      },
    });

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
    renderCard({
      syncSettings: {
        plaid: { enabled: true, intervalMinutes: 360, timeoutMinutes: 5 },
      },
    });

    await replaceInput(user, "Sync timeout (minutes)", "0");
    await user.click(screen.getByRole("button", { name: "Save" }));

    expect(
      screen.getByText("Enter a whole number between 1 and 60 minutes"),
    ).toBeInTheDocument();
    expect(api.updateInstanceSettings).not.toHaveBeenCalled();
  });

  it("rejects a timeout above 60 minutes without calling the RPC", async () => {
    const user = userEvent.setup();
    renderCard({
      syncSettings: {
        plaid: { enabled: true, intervalMinutes: 360, timeoutMinutes: 5 },
      },
    });

    await replaceInput(user, "Sync timeout (minutes)", "61");
    await user.click(screen.getByRole("button", { name: "Save" }));

    expect(
      screen.getByText("Enter a whole number between 1 and 60 minutes"),
    ).toBeInTheDocument();
    expect(api.updateInstanceSettings).not.toHaveBeenCalled();
  });

  it("rejects a timeout greater than or equal to the interval without calling the RPC", async () => {
    const user = userEvent.setup();
    renderCard({
      syncSettings: {
        plaid: { enabled: true, intervalMinutes: 360, timeoutMinutes: 5 },
      },
    });

    await replaceInput(user, "How often (minutes)", "60");
    await replaceInput(user, "Sync timeout (minutes)", "60");
    await user.click(screen.getByRole("button", { name: "Save" }));

    expect(
      screen.getByText("Must be less than the sync interval"),
    ).toBeInTheDocument();
    expect(api.updateInstanceSettings).not.toHaveBeenCalled();
  });

  it("clears the cross-field timeout error when the interval changes", async () => {
    const user = userEvent.setup();
    renderCard({
      syncSettings: {
        plaid: { enabled: true, intervalMinutes: 360, timeoutMinutes: 5 },
      },
    });

    await replaceInput(user, "How often (minutes)", "60");
    await replaceInput(user, "Sync timeout (minutes)", "60");
    await user.click(screen.getByRole("button", { name: "Save" }));
    expect(
      screen.getByText("Must be less than the sync interval"),
    ).toBeInTheDocument();

    await replaceInput(user, "How often (minutes)", "90");

    expect(
      screen.queryByText("Must be less than the sync interval"),
    ).not.toBeInTheDocument();
  });

  it("shows a dismissible error alert when saving fails", async () => {
    const user = userEvent.setup();
    api.updateInstanceSettings.mockRejectedValue(new Error("network down"));
    renderCard();

    await user.click(
      screen.getByRole("switch", { name: "Sync automatically" }),
    );
    await user.click(screen.getByRole("button", { name: "Save" }));

    const alert = await screen.findByRole("alert");
    expect(within(alert).getByText("Could not save sync settings")).toBeVisible();
    expect(within(alert).getByText("network down")).toBeVisible();

    await user.click(within(alert).getByRole("button"));
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
  });
});
