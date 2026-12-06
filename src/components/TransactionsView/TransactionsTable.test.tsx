import { MantineProvider } from "@mantine/core";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { ComponentProps } from "react";
import { describe, expect, it, vi } from "vitest";
import type { Transaction } from "../../models";
import { theme } from "../../theme.js";
import { TransactionsTable } from "./TransactionsTable.js";

const sample: Transaction = {
  id: "txn-1",
  accountId: "acc-1",
  categoryId: "cat-1",
  amount: "12.50",
  transactionName: "Coffee",
  merchantName: "Starbucks",
  needsReview: false,
  pending: false,
};

function renderTable(
  props: Partial<ComponentProps<typeof TransactionsTable>> = {},
) {
  return render(
    <MantineProvider theme={theme}>
      <TransactionsTable
        transactions={[sample]}
        accountNameById={new Map([["acc-1", "Checking"]])}
        categoryNameById={new Map([["cat-1", "Dining"]])}
        {...props}
      />
    </MantineProvider>,
  );
}

describe("TransactionsTable", () => {
  it("renders transaction fields with resolved account and category labels", () => {
    renderTable();

    const headers = screen
      .getAllByRole("columnheader")
      .map((h) => h.textContent);
    expect(headers).toEqual([
      "",
      "Merchant",
      "Transaction",
      "Account",
      "Category",
      "Amount",
    ]);
    expect(screen.getByText("Coffee")).toBeInTheDocument();
    expect(screen.getByText("Starbucks")).toBeInTheDocument();
    expect(screen.getByText("Checking")).toBeInTheDocument();
    expect(screen.getByText("Dining")).toBeInTheDocument();
    expect(screen.getByText(/\+.*12\.50/)).toBeInTheDocument();
  });

  it("shows unsigned magnitude for negatives and a plus for positives", () => {
    renderTable({
      transactions: [
        { ...sample, id: "txn-out", amount: "-9.99", transactionName: "Out" },
        { ...sample, id: "txn-in", amount: "5.00", transactionName: "In" },
      ],
    });

    expect(screen.getByText(/^\$9\.99$/)).toBeInTheDocument();
    expect(screen.getByText(/^\+\$5\.00$/)).toBeInTheDocument();
  });

  it("falls back to ids when labels are missing and shows em dash without category or merchant", () => {
    renderTable({
      transactions: [
        {
          id: "txn-2",
          accountId: "acc-missing",
          amount: "1.00",
          transactionName: "Unknown",
          needsReview: false,
          pending: false,
        },
      ],
      accountNameById: new Map(),
      categoryNameById: new Map(),
    });

    expect(screen.getByText("acc-missing")).toBeInTheDocument();
    expect(screen.getAllByText("—")).toHaveLength(2);
  });

  it("shows an em dash when merchantName is empty", () => {
    renderTable({
      transactions: [
        {
          ...sample,
          id: "txn-empty-merchant",
          merchantName: "   ",
        },
      ],
    });

    expect(screen.getByText("Coffee")).toBeInTheDocument();
    expect(screen.getByText("—")).toBeInTheDocument();
    expect(screen.queryByText("Starbucks")).not.toBeInTheDocument();
  });

  it("calls onRowOpen when a row is clicked", async () => {
    const user = userEvent.setup();
    const onRowOpen = vi.fn();
    renderTable({ onRowOpen });

    await user.click(screen.getByText("Coffee"));
    expect(onRowOpen).toHaveBeenCalledWith(sample);
  });

  it("renders a category editor without opening the transaction row", async () => {
    const user = userEvent.setup();
    const onRowOpen = vi.fn();
    const onChange = vi.fn();
    renderTable({
      onRowOpen,
      renderCategory: (transaction) => (
        <button onClick={() => onChange(transaction.id)}>
          Change category
        </button>
      ),
    });

    await user.click(screen.getByRole("button", { name: "Change category" }));
    expect(onChange).toHaveBeenCalledExactlyOnceWith("txn-1");
    expect(onRowOpen).not.toHaveBeenCalled();
    expect(screen.queryByText("Dining")).not.toBeInTheDocument();
    await user.click(screen.getByText("Coffee"));
    expect(onRowOpen).toHaveBeenCalledExactlyOnceWith(sample);
  });

  it("does not treat the row as a button when onRowOpen is omitted", async () => {
    const user = userEvent.setup();
    renderTable();

    await user.click(screen.getByText("Coffee"));
    // No handler - click should not throw; row has no button role.
    expect(screen.queryByRole("button")).not.toBeInTheDocument();
  });

  it("sections rows under a header per transaction date", () => {
    renderTable({
      transactions: [
        {
          ...sample,
          id: "a",
          transactionName: "Older",
          transactionDate: new Date("2024-03-01T00:00:00Z"),
        },
        {
          ...sample,
          id: "b",
          transactionName: "Newer",
          transactionDate: new Date("2024-03-05T00:00:00Z"),
        },
      ],
    });

    const sections = screen.getAllByRole("rowgroup").slice(1);
    expect(sections).toHaveLength(2);
    expect(within(sections[0]).getByRole("rowheader")).toHaveTextContent(
      /March 5, 2024/,
    );
    expect(within(sections[0]).getByText("Newer")).toBeInTheDocument();
    expect(within(sections[1]).getByRole("rowheader")).toHaveTextContent(
      /March 1, 2024/,
    );
    expect(within(sections[1]).getByText("Older")).toBeInTheDocument();
  });

  it("renders vertical column divider lines", () => {
    const { container } = renderTable();
    const table = container.querySelector("table");
    expect(table).toHaveAttribute("data-with-table-border", "true");
    const cells = container.querySelectorAll("th, td");
    expect(cells.length).toBeGreaterThan(0);
    for (const cell of cells) {
      expect(cell).toHaveAttribute("data-with-column-border", "true");
    }
  });

  it("shows the placeholder in the leading cell unless renderLeading is given", () => {
    const { container } = renderTable();
    expect(container.querySelector("[aria-hidden]")).toBeInTheDocument();
    expect(screen.queryByRole("button")).not.toBeInTheDocument();
  });

  it("renders renderLeading in the leading cell without opening the row", async () => {
    const onRowOpen = vi.fn();
    const onLeadingClick = vi.fn();
    renderTable({
      onRowOpen,
      renderLeading: (transaction) => (
        <button onClick={onLeadingClick}>
          Lead {transaction.transactionName}
        </button>
      ),
    });

    await userEvent.click(screen.getByRole("button", { name: "Lead Coffee" }));
    expect(onLeadingClick).toHaveBeenCalledOnce();
    expect(onRowOpen).not.toHaveBeenCalled();
  });

  it("shows a Pending badge only when transaction.pending is true", () => {
    renderTable({
      transactions: [
        { ...sample, id: "settled", transactionName: "Settled", pending: false },
        { ...sample, id: "pending", transactionName: "Auth Hold", pending: true },
      ],
    });

    const settledRow = screen.getByText("Settled").closest("tr");
    const pendingRow = screen.getByText("Auth Hold").closest("tr");
    expect(settledRow).not.toBeNull();
    expect(pendingRow).not.toBeNull();
    expect(within(settledRow!).queryByText("Pending")).not.toBeInTheDocument();
    expect(within(pendingRow!).getByText("Pending")).toBeInTheDocument();
  });
});
