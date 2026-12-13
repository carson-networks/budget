import { screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { AccountIntegration, AccountKind } from "../../../models";
import type { Account } from "../../../models";
import { renderWithProviders } from "../../../test/renderWithProviders.js";
import { wireAccount } from "../../../test/wire.js";

const { navigateMock } = vi.hoisted(() => ({
  navigateMock: vi.fn(),
}));

vi.mock(import("react-router-dom"), async (importOriginal) => {
  const actual = await importOriginal();
  return {
    ...actual,
    useNavigate: () => navigateMock,
  };
});

const api = vi.hoisted(() => ({
  listAccounts: vi.fn(),
  syncAccounts: vi.fn(),
}));
vi.mock("../../../connectRPC/connect.js", () => ({
  accountClient: api,
}));

vi.mock(import("../../../plaid/usePlaidLinkToken.js"), () => ({
  prefetchPlaidLinkToken: vi.fn(),
}));

vi.mock(import("../../../plaid/useConnectedAccountFlow.js"), () => ({
  useConnectedAccountFlow: () => ({
    startLink: vi.fn(),
    tokenError: null,
    exchangeError: null,
    dismissTokenError: vi.fn(),
    dismissExchangeError: vi.fn(),
  }),
}));

vi.mock(import("../CreateManualAccountModal/Modal.js"), () => ({
  default: () => <></>,
}));

vi.mock(import("../EditAccountModal/Modal.js"), () => ({
  default: ({
    open,
    account,
  }: {
    open: boolean;
    account: Account | null;
  }) =>
    open && account ? (
      <div role="dialog" aria-label="Account settings">
        Settings for {account.name}
      </div>
    ) : (
      <></>
    ),
}));

import AccountsView from "./AccountsView.js";

const cashAccount: Account = {
  id: "acc-budget",
  name: "House Fund",
  accountKind: AccountKind.Cash,
  subType: "Checking",
  balance: "42.00",
  startingBalance: "0",
  integration: AccountIntegration.Manual,
};

const plaidAccount: Account = {
  id: "acc-plaid",
  name: "Chase Checking",
  accountKind: AccountKind.Cash,
  subType: "Checking",
  balance: "250.00",
  startingBalance: "0",
  integration: AccountIntegration.Plaid,
};

const financeKitAccount: Account = {
  id: "acc-fk",
  name: "Apple Cash",
  accountKind: AccountKind.Cash,
  subType: "apple_cash",
  balance: "75.00",
  startingBalance: "0",
  integration: AccountIntegration.FinanceKit,
};

function mockAccounts(accounts: Account[]) {
  api.listAccounts.mockResolvedValue({ accounts: accounts.map(wireAccount) });
}

function renderAccountsView() {
  return renderWithProviders(<AccountsView />);
}

describe("AccountsView", () => {
  beforeEach(() => {
    navigateMock.mockClear();
    api.listAccounts.mockReset();
    api.syncAccounts.mockReset();
    api.syncAccounts.mockResolvedValue({});
    mockAccounts([]);
  });

  it("shows loading state while accounts are loading", () => {
    api.listAccounts.mockReturnValue(new Promise(() => {}));

    renderAccountsView();

    expect(screen.getByText("Loading…")).toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: "Accounts" })).not.toBeInTheDocument();
  });

  it("shows an error alert when the accounts query fails", async () => {
    api.listAccounts.mockRejectedValue(new Error("network failed"));

    renderAccountsView();

    expect(await screen.findByText("network failed")).toBeInTheDocument();
    expect(screen.getByRole("alert")).toBeInTheDocument();
  });

  it("shows an empty-state hint when there are no accounts", async () => {
    renderAccountsView();

    expect(
      await screen.findByText(
        /No accounts yet\. Use the Add account button to add one\./,
      ),
    ).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "Accounts" })).toBeInTheDocument();
  });

  it("renders segment headers and account rows when accounts exist", async () => {
    mockAccounts([cashAccount]);

    renderAccountsView();

    expect(await screen.findByText("Cash")).toBeInTheDocument();
    expect(screen.getByText("House Fund")).toBeInTheDocument();
    expect(screen.queryByText(/No accounts yet/)).not.toBeInTheDocument();
  });

  it("navigates to the account detail route when a row is clicked", async () => {
    const user = userEvent.setup();
    mockAccounts([cashAccount]);

    renderAccountsView();

    await user.click(await screen.findByText("House Fund"));

    expect(navigateMock).toHaveBeenCalledWith("/accounts/acc-budget");
  });

  it("opens account settings when the row settings button is clicked", async () => {
    const user = userEvent.setup();
    mockAccounts([cashAccount]);

    renderAccountsView();

    const settings = await screen.findByRole("button", {
      name: "Settings for House Fund",
    });
    expect(
      screen.queryByRole("dialog", { name: "Account settings" }),
    ).not.toBeInTheDocument();

    await user.click(settings);

    expect(
      screen.getByRole("dialog", { name: "Account settings" }),
    ).toBeInTheDocument();
    expect(screen.getByText("Settings for House Fund")).toBeInTheDocument();
    expect(navigateMock).not.toHaveBeenCalled();
  });

  it("hides header Sync when only Manual and FinanceKit accounts exist", async () => {
    mockAccounts([cashAccount, financeKitAccount]);

    renderAccountsView();

    expect(await screen.findByText("House Fund")).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Sync" }),
    ).not.toBeInTheDocument();
  });

  it("syncs all accounts from the header button and disables sync controls while pending", async () => {
    const user = userEvent.setup();
    let resolveSync!: () => void;
    api.syncAccounts.mockReturnValue(
      new Promise<object>((resolve) => {
        resolveSync = () => resolve({});
      }),
    );
    mockAccounts([plaidAccount, cashAccount]);

    renderAccountsView();

    const syncButton = await screen.findByRole("button", { name: "Sync" });
    const rowSyncButton = screen.getByRole("button", {
      name: "Sync Chase Checking",
    });

    await user.click(syncButton);

    expect(api.syncAccounts).toHaveBeenCalledExactlyOnceWith({ accountIds: [] });
    expect(syncButton).toBeDisabled();
    expect(rowSyncButton).toBeDisabled();

    resolveSync();
    await waitFor(() => expect(syncButton).toBeEnabled());
    expect(rowSyncButton).toBeEnabled();
  });

  it("shows a dismissible error alert when syncing fails", async () => {
    const user = userEvent.setup();
    api.syncAccounts.mockRejectedValue(new Error("sync already in progress"));
    mockAccounts([plaidAccount]);

    renderAccountsView();

    await user.click(await screen.findByRole("button", { name: "Sync" }));

    expect(await screen.findByText("Could not sync accounts")).toBeInTheDocument();
    expect(screen.getByText("sync already in progress")).toBeInTheDocument();

    const closeButton = screen
      .getByRole("alert")
      .querySelector("button") as HTMLButtonElement;
    await user.click(closeButton);
    expect(
      screen.queryByText("Could not sync accounts"),
    ).not.toBeInTheDocument();
  });

  it("syncs a single Plaid account from its row action without navigating", async () => {
    const user = userEvent.setup();
    mockAccounts([plaidAccount, financeKitAccount, cashAccount]);

    renderAccountsView();

    const rowSync = await screen.findByRole("button", {
      name: "Sync Chase Checking",
    });
    expect(
      screen.queryByRole("button", { name: "Sync Apple Cash" }),
    ).not.toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Sync House Fund" }),
    ).not.toBeInTheDocument();

    await user.click(rowSync);

    expect(api.syncAccounts).toHaveBeenCalledExactlyOnceWith({
      accountIds: ["acc-plaid"],
    });
    expect(navigateMock).not.toHaveBeenCalled();
  });
});
