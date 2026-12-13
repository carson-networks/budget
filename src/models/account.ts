import {
  AccountIntegration as WireAccountIntegration,
  type Account as WireAccount,
} from "../connectRPC/types";
import { optionalDateFromTimestamp } from "./timestamp.js";

export enum AccountKind {
  Unspecified = 0,
  Cash = 1,
  CreditCards = 2,
}

export enum AccountIntegration {
  Unspecified = 0,
  Manual = 1,
  Plaid = 2,
  FinanceKit = 3,
}

export type Account = {
  id: string;
  name: string;
  accountKind: AccountKind;
  subType: string;
  balance: string;
  startingBalance: string;
  createdAt?: Date;
  integration: AccountIntegration;
  lastSyncedAt?: Date;
  creditLimit?: string;
};

export function mapAccount(wire: WireAccount): Account {
  return {
    id: wire.id,
    name: wire.name,
    accountKind: wire.type as unknown as AccountKind,
    subType: wire.subType,
    balance: wire.balance,
    startingBalance: wire.startingBalance,
    createdAt: optionalDateFromTimestamp(wire.createdAt),
    integration: integrationFromWireAccount(wire),
    lastSyncedAt: optionalDateFromTimestamp(wire.lastSyncedAt),
    creditLimit: wire.creditLimit,
  };
}

function integrationFromWireAccount(wire: WireAccount): AccountIntegration {
  switch (wire.integration) {
    case WireAccountIntegration.MANUAL:
      return AccountIntegration.Manual;
    case WireAccountIntegration.PLAID:
      return AccountIntegration.Plaid;
    case WireAccountIntegration.FINANCEKIT:
      return AccountIntegration.FinanceKit;
    case WireAccountIntegration.UNSPECIFIED:
    default:
      return AccountIntegration.Unspecified;
  }
}

export function canTriggerSync(account: Account): boolean {
  return account.integration === AccountIntegration.Plaid;
}

export function hasSyncableAccounts(accounts: Account[]): boolean {
  return accounts.some(canTriggerSync);
}

export function showsLastSyncedAt(account: Account): boolean {
  return (
    account.integration === AccountIntegration.Plaid ||
    account.integration === AccountIntegration.FinanceKit
  );
}
