# Phase 6: after the first insert

[Overview](README.md) · [Working rules](working-rules.md) · [Sync contract](sync-contract.md) · Previous: [Phase 5](phase-5-transactions.md) · Next: [Phase 7](phase-7-background-sync.md)

Read the working rules before starting any task here.

**Depends on:** Server tasks need `P5-S1`. `P6-A1` needs `P5-A1`; the exit check needs both. See [Parallel work](README.md#parallel-work).

**Outcome:** the data stays correct as things change. A pending charge takes its final amount when it settles, rejected and deleted charges are removed, balances and credit limits match Wallet (mapped on `budget-server`), a full resync repairs both missing rows and stray orphaned rows statlessly, and `budget-server` records when each account last synced.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [ ] | P6-S1 | Pending, updates, deletes | budget-server | Agent |
| [ ] | P6-S2 | Raw balance mapping, credit limit, last-synced, orphan reconcile | budget-server | Agent |
| [ ] | P6-A1 | Trailing balance/credit-limit/reconcile push and full resync UI | budget | Agent |
| [ ] | — | Exit check passed | — | Human |

The pending flag, credit limit and last-synced time are stored and returned by the API in this phase; they become visible in the web UI in phase 8. Check them here through the API or the database. The app already sends updates and deletes from phase 5; the server ignored them until now.

## Tasks

### P6-S1 Pending, updates, deletes

- Migration: `ALTER TABLE transactions ADD COLUMN pending BOOLEAN NOT NULL DEFAULT FALSE;`
- Carry `pending` through the transaction model, insert, update and list, and populate `Transaction.pending` (field defined in phase 3).
- `PushChanges`, replacing the phase 5 "ignored" behaviour:
  - Insert sets `pending` from the status (`AUTHORIZED` / `PENDING` → `true`; `BOOKED` → `false`).
  - An upsert whose ID already has a link updates amount, name, merchant, date and `pending` when any differ (bumping `financekit_transaction_links.updated_at`), and counts as `updated`; otherwise `unchanged`. Category and `needs_review` are never touched by an update.
  - A `rejected` status, or an ID in `deleted_transaction_ids`, deletes the transaction and its link and counts as `deleted`. Deleting an ID with no link is not an error.
- Actions with tests: `financekit_update_transaction.go`, `financekit_remove_transaction.go`.

Acceptance: migration applies and rolls back; tests for pending → booked with an amount change, a no-op update, category and review flag preserved across an update, rejected on first sight (never inserted), rejected after insert, delete of an unknown ID; existing Plaid and manual behaviour unchanged (all existing tests pass untouched).

### P6-S2 Raw balance mapping, credit limit, last-synced, orphan reconcile

- Migration: `accounts.credit_limit`, `accounts.balance_as_of`, and `syncs.last_synced_at` from the contract.
- `PushChanges`:
  - `balance_snapshot` → `accounts.balance` and `accounts.balance_as_of` through action `financekit_set_account_balance.go`, applying the contract's server-side rules by `accounts.account_type`:
    - `ACCOUNT_TYPE_CREDIT_CARDS` (liability): uses `booked` only (ignores `available` if `booked` is absent); `!is_credit` (`.debit`) is positive (amount owed) and `is_credit` is negative.
    - `ACCOUNT_TYPE_CASH` (asset): uses `booked` when present, falling back to `available`; `is_credit` is positive and `!is_credit` is negative.
    - Ignored when the selected entry's `as_of` is older than `accounts.balance_as_of`.
  - `credit_limit` → `accounts.credit_limit`; refused with `InvalidArgument` on a cash account.
  - `reconcile` (`ReconcileTransactions.present_transaction_ids`): deletes any linked transaction on that account whose `financekit_transaction_id` is not in `present_transaction_ids` (counting removed rows in `deleted`), and clears `needs_reconcile = FALSE` on `financekit_account_links`.
  - Every successful `PushChanges` sets `syncs.last_synced_at = NOW()`, including a trailing snapshot-only push with zero transaction changes.
- Populate `Account.credit_limit` and `Account.last_synced_at` in `AccountService.ListAccounts` and in `FinanceKitService.ListAccounts`.

Acceptance: tests for liability `booked`-only selection and sign, asset `booked ?? available` fallback and sign, stale `as_of` ignored, credit limit on card and refused on cash, `last_synced_at` advancing on a snapshot-only push, `ResetAccountSync` + replay + `reconcile` re-inserting missing rows, removing stray linked rows (including `present_transaction_ids = []`), preserving categories on surviving rows, and clearing `needs_reconcile`; migration applies and rolls back.

### P6-A1 Trailing balance/credit-limit/reconcile push and full resync UI

- After each owned account's transaction chunk loop finishes (whether 0 chunks or many), `SyncEngine` reads `currentBalance(forAccountID:)` and—when `needsReconcile` is true on that link (from `ListAccounts` or from an `.invalidToken` `resetAccountSync` during the run)—reads `source.transactions(accountID:)` to collect all live non-rejected transaction IDs, then sends **one uniform trailing `PushChanges`** carrying raw `WalletBalance?` (encoded as `AccountBalanceSnapshot` in `BudgetClient`), `creditLimit` (for `.liability` accounts only), `expectedSyncVersion`, and optional `reconcileTransactionIDs`.
- **Full Resync** per account: `SyncRunning` gains `resync(financeKitAccountID:)`, implemented on `SyncEngine` to call `BudgetAPI.resetAccountSync` (`transaction_token = NULL`, `needs_reconcile = TRUE`, bump `sync_version`) and immediately run sync so all transactions, balances, credit limits, and orphan reconciliation execute end to end.
- Account detail screen (`AccountDetailView` + `AccountDetailModel` in `Features`, depending directly on `SyncRunning`, `BudgetAPI`, `SettingsStoring`, and `FinanceDataSource`): shows balance, credit limit, last sync time, **Sync Now**, **Full Resync** (behind a confirmation), and **Stop Syncing**. Apply `.privacySensitive()` to balances and credit limit.

Acceptance: `BudgetClientTests` covers `balance_snapshot` and `reconcile` JSON encoding; `AccountDetailModel` tests against `FakeSyncRunner` and `FakeBudgetAPI` for each action; `SyncEngine` tests for trailing snapshot push on 0-transaction runs, credit limit sent only for liability accounts, `needsReconcile` sending `reconcileTransactionIDs` only after all transaction chunks finish (including resume after a mid-resync interruption), and **Full Resync** calling `resetAccountSync` then syncing; in the Simulator against `make start-local`, pending → booked, rejected, deleted, balance, credit limit, and orphan prune end in the right server state.

## Exit check

- A new purchase is stored with `pending` true; after it settles the same transaction has its final amount and `pending` false.
- Balances for each account in the web UI match the Wallet app.
- The Apple Card's credit limit is stored (check through the API).
- `last_synced_at` advances after a sync.
- Delete a FinanceKit transaction's row by hand in the database, and insert a stray linked row; run **Full Resync**: the deleted row comes back and the stray row is removed, while existing categories stay intact.
- If a rejected charge occurs, it disappears from the web UI.
