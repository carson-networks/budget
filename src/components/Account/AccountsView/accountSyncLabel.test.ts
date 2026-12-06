import { describe, expect, it } from "vitest";
import { AccountIntegration, AccountKind } from "../../../models";
import type { Account } from "../../../models";
import { accountSyncLabel } from "./accountSyncLabel.js";

function makeAccount(integration: AccountIntegration): Account {
  return {
    id: "acc-1",
    name: "Account",
    accountKind: AccountKind.Cash,
    subType: "Checking",
    balance: "0",
    startingBalance: "0",
    integration,
  };
}

describe("accountSyncLabel", () => {
  it.each([
    [AccountIntegration.FinanceKit, "Apple Wallet"],
    [AccountIntegration.Plaid, "Plaid"],
    [AccountIntegration.Manual, "Manual"],
    [AccountIntegration.Unspecified, "Manual"],
  ])("returns %s label as %s", (integration, expected) => {
    expect(accountSyncLabel(makeAccount(integration))).toBe(expected);
  });
});
