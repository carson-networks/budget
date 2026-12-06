import { describe, expect, it } from "vitest";
import { AccountIntegration, AccountKind } from "../../../models";
import type { Account } from "../../../models";
import {
  accountSyncLabel,
  formatLastSyncedAt,
  isFinanceKitSyncStale,
  STALE_SYNC_HOURS,
} from "./accountSyncLabel.js";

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

describe("isFinanceKitSyncStale", () => {
  const now = new Date("2026-04-10T12:00:00.000Z");

  it("returns false before the first sync", () => {
    expect(isFinanceKitSyncStale(undefined, now)).toBe(false);
  });

  it("returns false when synced within 48 hours", () => {
    const recent = new Date(now.getTime() - 2 * 60 * 60 * 1000);
    const exactBoundary = new Date(
      now.getTime() - STALE_SYNC_HOURS * 60 * 60 * 1000,
    );
    expect(isFinanceKitSyncStale(recent, now)).toBe(false);
    expect(isFinanceKitSyncStale(exactBoundary, now)).toBe(false);
  });

  it("returns true when last sync is older than 48 hours", () => {
    const stale = new Date(
      now.getTime() - (STALE_SYNC_HOURS * 60 * 60 * 1000 + 1),
    );
    expect(isFinanceKitSyncStale(stale, now)).toBe(true);
  });
});

describe("formatLastSyncedAt", () => {
  it("returns Never when lastSyncedAt is undefined", () => {
    expect(formatLastSyncedAt(undefined)).toBe("Never");
  });

  it("formats a date when present", () => {
    const formatted = formatLastSyncedAt(new Date("2026-04-10T12:00:00.000Z"));
    expect(formatted).not.toBe("Never");
    expect(formatted.length).toBeGreaterThan(0);
  });
});
