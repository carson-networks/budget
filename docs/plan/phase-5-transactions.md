# Phase 5: transactions

[Overview](README.md) · [Working rules](working-rules.md) · [Sync contract](sync-contract.md) · Previous: [Phase 4b](phase-4b-account-sync-repair.md) · Next: [Phase 6](phase-6-after-first-insert.md)

Read the working rules before starting any task here.

**Depends on:** `P5-S1` needs `P4b-S1`. `P5-A1` needs `P4b-A3` and can be built against fakes before `P5-S1` merges; `P5-A2` needs `P5-A1`; the exit check needs `P5-S1` and phase 4b. See [Parallel work](README.md#parallel-work).

**Outcome:** **Sync Now** in the app puts transactions in budget-server with the right sign, date and name, and syncing again adds nothing. Foreground only; updates, deletes, balances, credit limits and orphan reconciliation come in phase 6.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [x] | P5-S1 | Idempotent insert through `PushChanges` | budget-server | Agent |
| [x] | P5-A1 | `SyncEngine` and chunked server token commits | budget | Agent |
| [ ] | P5-A2 | Sync now, foreground sync, status and banners | budget | Agent |
| [ ] | — | Exit check passed | — | Human |

## Tasks

### P5-S1 Idempotent insert through `PushChanges`

- Migration: `financekit_transaction_links` from the contract (no `seen_at` column). Storage in `internal/storage/financekit/` gains `AdvanceAccountSyncState` (updates `transaction_token` when provided, optionally clears `needs_reconcile`, and increments `sync_version`).
- Action `financekit_add_transactions.go`: for one account, inserts each transaction whose FinanceKit ID has no link, with its link row, and reports inserted and unchanged counts. Mapping per the contract: sign from `is_credit`, `transaction_name = merchant_name ?? description`, `merchant_name`, `transaction_date`, `needs_review = true`, no category.
- Implement `PushChanges` for inserts, replacing its `Unimplemented` response:
  - Locks the link row via `FindAccountLinkForUpdate` (`financekit_account_id`); `NotFound` if unlinked; `FailedPrecondition` if the caller is not the owner.
  - Checks `expected_sync_version` when set; returns `Aborted` if it does not match the locked link's `sync_version`.
  - An ID that already has a link is counted as `unchanged` and left alone in this phase.
  - `deleted_transaction_ids`, `balance_snapshot`, `credit_limit`, `reconcile`, and the `pending` and `rejected` statuses are accepted and ignored until phase 6; a `rejected` item is skipped. Legacy `balance`, `full_resync`, and `resync_complete` fields remain ignored.
  - Saves `next_transaction_token` (when set), increments `sync_version` via `AdvanceAccountSyncState`, and returns the new `sync_version` in `PushChangesResponse`.
  - More than 500 transactions → `InvalidArgument`. The whole batch (transactions + token/version update) is one Postgres transaction.

Acceptance: tests for a repeated batch (second call: all `unchanged`, no row changed), a mixed batch, ownership and scoping (unlinked, other key's account), stale `expected_sync_version` returning `Aborted` without modifying rows, `next_transaction_token` advancing atomically with inserts and returning the new `sync_version`, sign and name fallback on the server for both indicators, and a 500-item batch finishing well inside the 30 s write timeout.

### P5-A1 `SyncEngine` and chunked server token commits

The engine in `Sync`, following the "Sync run" steps in the contract (no local outbox, no local token store, and no upfront `GetStatus` call).

- `SyncEngine` actor (conforming to `SyncRunning` in `Domain`) with `run(trigger:)`, built by `Dependencies.live` and given `SettingsStoring`, `FinanceDataSource`, and `BudgetAPI` through its `init`:
  - Serializes in-process runs.
  - Loads credentials from `SettingsStoring` (exiting quietly if not configured), then calls `BudgetAPI.listAccounts` and `FinanceDataSource.accounts()` (stopping immediately on `.unauthenticated`, or quietly as "will retry" on `.unreachable` or `.dataUnavailable`).
  - Per owned readable Wallet account, tracks `expectedSyncVersion` from its `AccountSyncState` and streams `transactionChangeChunks(accountID:since:)` straight through since its server-saved `transactionToken`, splits any >500-item chunk into sub-batches of at most 500, and calls `BudgetAPI.pushChanges` per sub-batch passing `upserted: [WalletTransaction]` (`chunk.inserted + chunk.updated`) and `deletedIDs: [UUID]` (`chunk.deleted`) directly (`BudgetClient` maps `WalletTransaction` directly to `Financekit_V1_WalletTransaction`; there is no intermediate transaction mapping type in `Domain`).
  - Passes `nextTransactionToken = chunk.newToken` only on the final sub-batch of each chunk, advancing local `expectedSyncVersion` from every `PushChangesResult.syncVersion`.
- Because a chunk's `nextTransactionToken` is sent only on its final sub-batch and committed atomically by `budget-server` in the same Postgres transaction, a crash or failure mid-chunk leaves the server's token at the previous chunk boundary; on the next run `FinanceStore` yields the chunk again and any already-pushed sub-batches replay safely as `unchanged` via `PushChanges` idempotency. Meanwhile, completed earlier chunks are never re-read or re-sent.
- Error handling per the contract: `.unauthenticated` stops the run and surfaces auth attention; `.notFound` stops syncing that account (removed on server); `.aborted` exits that account quietly (another process already committed newer state); `.dataUnavailable` and `.unreachable` end the run quietly as "will retry" without advancing unsent tokens; `.invalidToken` calls `BudgetAPI.resetAccountSync(financeKitAccountID:)` and restarts that account once from `nil` (with a single-retry guard).
- `BudgetAPI`, `ConnectBudgetAPI`, `LoggingBudgetAPI`, and `FakeBudgetAPI` gain `pushChanges` and `resetAccountSync`, and `BudgetAPIError` gains `.notFound`, `.invalidArgument`, and `.aborted`. `LoggingBudgetAPI` automatically appends sanitized call entries (including `PushChanges` counts) to `CallLog`.

Acceptance, all against the fakes:
- `BudgetClientTests` checks `PushChanges` and `ResetAccountSync` request bodies against captured JSON (confirming unsigned decimal strings, `is_credit`, timestamps, `expected_sync_version`, and `next_transaction_token`) and maps `.aborted`, `.notFound`, and `.invalidArgument`.
- A run against the sample `FakeFinanceDataSource` produces the expected requests with no `GetStatus` call.
- Running twice sends no transaction batches the second time.
- Multi-chunk progression: when chunk 1 succeeds and chunk 2 fails, chunk 1's `nextTransactionToken` is committed on `FakeBudgetAPI` so the next run starts directly at chunk 2 without resending chunk 1.
- Single 1,200-transaction chunk split into three batches of <=500: `nextTransactionToken` is sent only on the third batch; a failure on the second batch leaves the server's token unadvanced, and the next run replays batch 1 idempotently (`unchanged`) and completes batches 2 and 3 with no duplicates or missing items.
- Stale `expectedSyncVersion` returning `.aborted` exits that account quietly without failing the run, and `.invalidToken` calls `resetAccountSync` and restarts once from `nil`.
- Offline `ListAccounts` or mid-account failure leaves unsent server tokens untouched, records the failure in `CallLog`, and recovers cleanly on the next run.

### P5-A2 Sync now, foreground sync, status and banners

- **Sync Now** toolbar button on the Accounts tab; pull-to-refresh does the same. A sync also starts when the app becomes active, throttled to at most once every five minutes (pure throttle helper in `Domain` with unit tests), driven by `SyncStatusModel` in `Features` (depending directly on `SyncRunning` and `CallLogStoring`).
- Per-account status line on `AccountRowView`: last sync result/counts or current problem.
- Global banner on the Accounts tab for states that need the person: key refused (`.unauthenticated`), endpoint unreachable for more than 24 hours, or Wallet access revoked (`.notAuthorized`).

Acceptance: `SyncStatusModel` tests against `FakeSyncRunner` and `InMemoryCallLogStore` for each status, throttle, and banner state; in the Simulator against `make start-local`, **Sync Now** puts the sample transactions into `budget-server`, records the `ListAccounts` and `PushChanges` calls in Diagnostics' Server Call Log, and shows the transactions in the web app.

## Exit check

- On the phone, add one account and tap **Sync Now**: the count in the web UI's transaction list matches the app's Diagnostics raw transaction count for that account (excluding rejected), purchases are negative, dates and names are right, and Diagnostics' Server Call Log shows the `PushChanges` call(s).
- Sync again: nothing new.
- Change a category in the web UI, sync again: the category is unchanged.
- Force-quit the app mid-sync on a large account, reopen, sync: no duplicates and nothing missing.
