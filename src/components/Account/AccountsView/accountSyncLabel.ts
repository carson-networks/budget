import type { Account } from "../../../models";
import { AccountIntegration } from "../../../models";

export const STALE_SYNC_HOURS = 48;
const STALE_SYNC_MS = STALE_SYNC_HOURS * 60 * 60 * 1000;

const lastSyncedFormatter = new Intl.DateTimeFormat(undefined, {
  dateStyle: "medium",
  timeStyle: "short",
});

/** Integration column label from {@link Account.integration}. */
export function accountSyncLabel(account: Account): string {
  switch (account.integration) {
    case AccountIntegration.FinanceKit:
      return "Apple Wallet";
    case AccountIntegration.Plaid:
      return "Plaid";
    case AccountIntegration.Manual:
    case AccountIntegration.Unspecified:
    default:
      return "Manual";
  }
}

/** True when a FinanceKit account has synced before and that sync is older than 48 hours. */
export function isFinanceKitSyncStale(
  lastSyncedAt: Date | undefined,
  now: Date = new Date(),
): boolean {
  if (!lastSyncedAt) {
    return false;
  }
  return now.getTime() - lastSyncedAt.getTime() > STALE_SYNC_MS;
}

/** Human-readable last-synced timestamp, or `"Never"` before the first sync. */
export function formatLastSyncedAt(lastSyncedAt: Date | undefined): string {
  if (!lastSyncedAt) {
    return "Never";
  }
  return lastSyncedFormatter.format(lastSyncedAt);
}
