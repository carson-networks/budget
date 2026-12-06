import { describe, expect, it } from "vitest";
import { timestampFromDate } from "@bufbuild/protobuf/wkt";
import {
  AccountIntegration as WireAccountIntegration,
  AccountType,
  type Account as WireAccount,
} from "../connectRPC/types";
import { AccountIntegration, AccountKind, mapAccount } from "./account.js";

describe("mapAccount", () => {
  it("maps wire fields to domain", () => {
    const createdAt = new Date("2020-01-01T00:00:00.000Z");
    const lastSyncedAt = new Date("2025-02-01T12:30:00.000Z");
    const wire: WireAccount = {
      $typeName: "account.v1.Account",
      $unknown: undefined,
      id: "id1",
      name: "Checking",
      type: AccountType.CASH,
      subType: "checking",
      balance: "120.50",
      startingBalance: "0",
      createdAt: timestampFromDate(createdAt),
      integration: WireAccountIntegration.MANUAL,
      lastSyncedAt: timestampFromDate(lastSyncedAt),
      creditLimit: "10000.00",
    };

    expect(mapAccount(wire)).toEqual({
      id: "id1",
      name: "Checking",
      accountKind: AccountKind.Cash,
      subType: "checking",
      balance: "120.50",
      startingBalance: "0",
      createdAt,
      integration: AccountIntegration.Manual,
      lastSyncedAt,
      creditLimit: "10000.00",
    });
  });

  it.each([
    [WireAccountIntegration.UNSPECIFIED, AccountIntegration.Unspecified],
    [WireAccountIntegration.MANUAL, AccountIntegration.Manual],
    [WireAccountIntegration.PLAID, AccountIntegration.Plaid],
    [WireAccountIntegration.FINANCEKIT, AccountIntegration.FinanceKit],
  ])("maps wire integration %s to domain %s", (wireIntegration, expected) => {
    const wire: WireAccount = {
      $typeName: "account.v1.Account",
      $unknown: undefined,
      id: "id1",
      name: "Checking",
      type: AccountType.CASH,
      subType: "checking",
      balance: "0",
      startingBalance: "0",
      integration: wireIntegration,
    };

    expect(mapAccount(wire).integration).toBe(expected);
  });
});
