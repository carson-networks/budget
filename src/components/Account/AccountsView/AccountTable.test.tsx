import { MantineProvider } from "@mantine/core";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import { AccountIntegration, AccountKind } from "../../../models";
import type { Account } from "../../../models";
import { theme } from "../../../theme.js";
import { AccountTable } from "./AccountTable.js";

const sample: Account = {
  id: "acc-1",
  name: "House Fund",
  accountKind: AccountKind.Cash,
  subType: "Checking",
  balance: "10",
  startingBalance: "10",
  integration: AccountIntegration.Manual,
};

describe("AccountTable", () => {
  it("calls onRowNavigate when a data cell is clicked", async () => {
    const user = userEvent.setup();
    const onRowNavigate = vi.fn();
    const onOpenEdit = vi.fn();

    render(
      <MantineProvider theme={theme}>
        <AccountTable
          accounts={[sample]}
          onRowNavigate={onRowNavigate}
          onOpenEdit={onOpenEdit}
        />
      </MantineProvider>,
    );

    await user.click(screen.getByText("House Fund"));
    expect(onRowNavigate).toHaveBeenCalledWith(sample);
    expect(onOpenEdit).not.toHaveBeenCalled();
  });

  it("calls onOpenEdit for the settings action without row navigation", async () => {
    const user = userEvent.setup();
    const onRowNavigate = vi.fn();
    const onOpenEdit = vi.fn();

    render(
      <MantineProvider theme={theme}>
        <AccountTable
          accounts={[sample]}
          onRowNavigate={onRowNavigate}
          onOpenEdit={onOpenEdit}
        />
      </MantineProvider>,
    );

    await user.click(
      screen.getByRole("button", { name: "Settings for House Fund" }),
    );
    expect(onOpenEdit).toHaveBeenCalledWith(sample);
    expect(onRowNavigate).not.toHaveBeenCalled();
  });

  it("shows Never for FinanceKit accounts before first sync without stale warning", () => {
    render(
      <MantineProvider theme={theme}>
        <AccountTable
          accounts={[
            {
              ...sample,
              id: "fk-never",
              name: "Apple Cash",
              integration: AccountIntegration.FinanceKit,
              lastSyncedAt: undefined,
            },
          ]}
          onRowNavigate={vi.fn()}
          onOpenEdit={vi.fn()}
        />
      </MantineProvider>,
    );

    expect(screen.getByText("Apple Wallet")).toBeInTheDocument();
    expect(screen.getByText("Last synced: Never")).toBeInTheDocument();
    expect(
      screen.queryByText(/open the iPhone app to sync/i),
    ).not.toBeInTheDocument();
  });

  it("shows a stale warning with app hint when FinanceKit sync is older than 48 hours", () => {
    const staleDate = new Date(Date.now() - 49 * 60 * 60 * 1000);
    render(
      <MantineProvider theme={theme}>
        <AccountTable
          accounts={[
            {
              ...sample,
              id: "fk-stale",
              name: "Savings",
              integration: AccountIntegration.FinanceKit,
              lastSyncedAt: staleDate,
            },
          ]}
          onRowNavigate={vi.fn()}
          onOpenEdit={vi.fn()}
        />
      </MantineProvider>,
    );

    expect(screen.getByText(/Last synced:/)).toBeInTheDocument();
    expect(screen.queryByText("Last synced: Never")).not.toBeInTheDocument();
    expect(
      screen.getByText(/open the iPhone app to sync/i),
    ).toBeInTheDocument();
  });

  it("shows credit limit and available credit for credit card rows with a limit", () => {
    render(
      <MantineProvider theme={theme}>
        <AccountTable
          accounts={[
            {
              ...sample,
              id: "fk-card",
              name: "Apple Card",
              accountKind: AccountKind.CreditCards,
              subType: "apple_card",
              balance: "1250.50",
              startingBalance: "0",
              integration: AccountIntegration.FinanceKit,
              lastSyncedAt: new Date(),
              creditLimit: "10000.00",
            },
          ]}
          onRowNavigate={vi.fn()}
          onOpenEdit={vi.fn()}
        />
      </MantineProvider>,
    );

    expect(screen.getByText("$1,250.50")).toBeInTheDocument();
    expect(screen.getByText("Available: $8,749.50")).toBeInTheDocument();
    expect(screen.getByText("Limit: $10,000.00")).toBeInTheDocument();
    expect(
      screen.queryByText(/open the iPhone app to sync/i),
    ).not.toBeInTheDocument();
  });

  it("shows Last synced and a sync button for Plaid rows without FinanceKit stale warning", async () => {
    const user = userEvent.setup();
    const onRowNavigate = vi.fn();
    const onSyncAccount = vi.fn();
    const plaidRow: Account = {
      ...sample,
      id: "plaid-1",
      name: "Chase Checking",
      integration: AccountIntegration.Plaid,
      lastSyncedAt: undefined,
    };

    render(
      <MantineProvider theme={theme}>
        <AccountTable
          accounts={[plaidRow]}
          onRowNavigate={onRowNavigate}
          onOpenEdit={vi.fn()}
          onSyncAccount={onSyncAccount}
        />
      </MantineProvider>,
    );

    expect(screen.getByText("Plaid")).toBeInTheDocument();
    expect(screen.getByText("Last synced: Never")).toBeInTheDocument();
    expect(
      screen.queryByText(/open the iPhone app to sync/i),
    ).not.toBeInTheDocument();

    await user.click(
      screen.getByRole("button", { name: "Sync Chase Checking" }),
    );
    expect(onSyncAccount).toHaveBeenCalledWith(plaidRow);
    expect(onRowNavigate).not.toHaveBeenCalled();
  });

  it("does not render a sync button for FinanceKit or Manual rows", () => {
    render(
      <MantineProvider theme={theme}>
        <AccountTable
          accounts={[
            sample,
            {
              ...sample,
              id: "fk-1",
              name: "Apple Cash",
              integration: AccountIntegration.FinanceKit,
            },
          ]}
          onRowNavigate={vi.fn()}
          onOpenEdit={vi.fn()}
          onSyncAccount={vi.fn()}
        />
      </MantineProvider>,
    );

    expect(
      screen.queryByRole("button", { name: /^Sync / }),
    ).not.toBeInTheDocument();
  });

  it("does not render a Starting Balance column", () => {
    render(
      <MantineProvider theme={theme}>
        <AccountTable
          accounts={[{ ...sample, balance: "250.00", startingBalance: "50.00" }]}
          onRowNavigate={vi.fn()}
          onOpenEdit={vi.fn()}
        />
      </MantineProvider>,
    );

    expect(
      screen.queryByRole("columnheader", { name: /starting balance/i }),
    ).not.toBeInTheDocument();
    expect(screen.getByText("$250.00")).toBeInTheDocument();
    expect(screen.queryByText("$50.00")).not.toBeInTheDocument();
  });
});
