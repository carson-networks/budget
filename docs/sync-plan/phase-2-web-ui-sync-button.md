# Phase 2: web UI sync button

[Overview](README.md) · [Working rules](working-rules.md) · Previous: [Phase 1](phase-1-server-sync-readiness.md) · Next: [Phase 3](phase-3-scheduled-sync-settings-and-log.md)

Read the working rules before starting any task here.

**Depends on:** No proto release needed (`accountClient.syncAccounts` is already generated). Tasks can be developed in parallel with Phase 1; the exit check needs Phase 1 deployed to `budget-server`.

**Outcome:** Users can trigger on-demand syncs for Plaid accounts from the **Accounts** page (all Plaid accounts or a single row) and from a Plaid account's **Transactions** page, with clear loading/error states and visible `Last synced` timestamps. FinanceKit and Manual accounts do not expose sync buttons.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [x] | P2-W1 | `accountMutations.sync` and pure sync-eligibility helpers | budget | Agent |
| [x] | P2-W2 | Accounts page Sync button, per-row Plaid sync action, and Plaid `Last synced` display | budget | Agent |
| [x] | P2-W3 | Single-account Sync button on `AccountTransactionsView` | budget | Agent |
| [ ] | — | Exit check passed | — | Human |

## Tasks

### P2-W1 `accountMutations.sync` and pure sync-eligibility helpers

- In `src/queries/accounts.ts`:
  - Add `accountMutations.sync` using `mutationOptions`:
    - `mutationKey: ["accounts", "sync"]`
    - `mutationFn: (accountIds: string[] = []) => rpc(accountClient.syncAccounts({ accountIds }))`
    - Spread `invalidatesOnSettled(accountQueries.all(), transactionQueries.all())` so accounts, balances, last-synced times, transaction lists, and budget totals all refresh when a sync finishes.
- In `src/components/Account/AccountsView/accountSyncLabel.ts` (or `src/models/account.ts` if shared across `AccountsView` and `AccountTransactionsView`):
  - Add pure helpers:
    - `canTriggerSync(account: Account): boolean` — returns `true` only when `account.integration === AccountIntegration.Plaid` (explicitly `false` for `FinanceKit`, `Manual`, and `Unspecified`).
    - `hasSyncableAccounts(accounts: Account[]): boolean` — returns `accounts.some(canTriggerSync)`.
    - `showsLastSyncedAt(account: Account): boolean` — returns `true` for `AccountIntegration.Plaid` and `AccountIntegration.FinanceKit` (`false` for `Manual` and `Unspecified`).
- Add unit tests in `src/queries/accounts.test.tsx` and `accountSyncLabel.test.ts` (or `src/models/account_test.ts`):
  - Verify `accountMutations.sync` calls `accountClient.syncAccounts` with both `[]` (sync all) and `["acc-1"]` (single account), and invalidates both `accountQueries.all()` and `transactionQueries.all()`.
  - Verify `canTriggerSync` returns `true` for Plaid and `false` for FinanceKit, Manual, and Unspecified.
  - Verify `showsLastSyncedAt` returns `true` for Plaid and FinanceKit, and `false` for Manual.

Acceptance: `pnpm lint`, `pnpm test`, and `pnpm build` pass.

### P2-W2 Accounts page Sync button, per-row Plaid sync action, and Plaid `Last synced` display

- In `src/components/Account/AccountsView/AccountsView.tsx`:
  - Wire `useMutation(accountMutations.sync)`.
  - In `ViewShell` `actions`, render a **Sync** `Button` (with `IconRefresh`, `variant="default"` or `"light"`) next to `AddAccountMenu` when `hasSyncableAccounts(accounts)` is true:
    - Clicking calls `syncMutation.mutate([])` (sync all pull-based accounts).
    - Shows `loading` state while a sync-all mutation is pending; disabled while any sync (all or single-row) is pending.
  - Show a dismissible error `Alert` (`title="Could not sync accounts"`) when `syncMutation.error` is set, clearing on dismiss or next attempt.
  - Track the currently syncing account ID (from `syncMutation.variables` when `syncMutation.isPending`) and pass `syncingAccountId`, `isSyncing`, and `onSyncAccount={(a) => syncMutation.mutate([a.id])}` down to `AccountTable`.
- In `src/components/Account/AccountsView/AccountTable.tsx`:
  - Show `Last synced: {formatLastSyncedAt(row.lastSyncedAt)}` for any account where `showsLastSyncedAt(row)` is true (both Plaid and FinanceKit).
  - Keep the 48-hour stale warning (`"Stale — open the iPhone app to sync"`) scoped strictly to FinanceKit accounts.
  - In the leading actions cell (or beside the settings gear), render a subtle `ActionIcon` (`IconRefresh`, `aria-label="Sync <name>"`) ONLY when `canTriggerSync(row)` is true (Plaid only; never rendered for FinanceKit or Manual).
    - Clicking stops row-navigation propagation and calls `onSyncAccount(row)`.
    - Shows `loading` when `syncingAccountId === row.id` and is `disabled` whenever `isSyncing` is true.
- Update `AccountsView.test.tsx` and `AccountTable.test.tsx`:
  - Header **Sync** button renders when at least one Plaid account exists and is hidden when only Manual/FinanceKit accounts exist.
  - Clicking header **Sync** calls `accountClient.syncAccounts({ accountIds: [] })`, disables controls while pending, and shows an error alert on rejection.
  - Per-row sync button renders for Plaid rows and does NOT render for FinanceKit or Manual rows; clicking it calls `accountClient.syncAccounts({ accountIds: [row.id] })` without navigating.
  - Plaid rows display `Last synced:` (and `"Never"` before first sync).

Acceptance: `pnpm lint`, `pnpm test`, and `pnpm build` pass; verified visually in `budget-stack` (`make start-local`).

### P2-W3 Single-account Sync button on `AccountTransactionsView`

- In `src/components/Account/AccountTransactionsView/AccountTransactionsView.tsx`:
  - Wire `useMutation(accountMutations.sync)`.
  - When `data.account` is loaded and `canTriggerSync(data.account)` is true, pass a **Sync** `Button` (`IconRefresh`, `loading={syncMutation.isPending}`) in `ViewShell` `actions` that calls `syncMutation.mutate([data.account.id])`.
  - Do not render the button for FinanceKit or Manual accounts.
  - Render a dismissible error `Alert` when `syncMutation.error` is present.
- Update `AccountTransactionsView.test.tsx`:
  - Verify the **Sync** button renders for a Plaid account, calls `accountClient.syncAccounts({ accountIds: [account.id] })`, and surfaces errors cleanly.
  - Verify the **Sync** button is NOT rendered for a FinanceKit or Manual account.

Acceptance: `pnpm lint`, `pnpm test`, and `pnpm build` pass; verified in `budget-stack` (`make start-local`) on Plaid, FinanceKit, and Manual account pages.

## Exit check

- On **Accounts**, clicking **Sync** syncs Plaid accounts, refreshes balances and `Last synced` timestamps, and pulls new transactions.
- Clicking a Plaid row's sync icon syncs that account without navigating into it.
- On a Plaid account's **Transactions** page, clicking **Sync** refreshes that account's transactions.
- Apple Wallet (FinanceKit) and Manual accounts show no sync buttons anywhere in the UI.
- Clicking Sync while another sync is already running shows the error cleanly without breaking the page.
