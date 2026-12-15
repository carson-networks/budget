# Phase 1: server sync readiness

[Overview](README.md) · [Working rules](working-rules.md) · Next: [Phase 2](phase-2-web-ui-sync-button.md)

Read the working rules before starting any task here.

**Depends on:** Nothing. Runs on `budget-server` with no `.proto` changes.

**Outcome:** `AccountService.SyncAccounts` is production-safe for both on-demand UI clicks and future scheduled runs: concurrent syncs cannot overlap, zero-change Plaid syncs still update `last_synced_at`, one failing Plaid item does not block others, long Plaid syncs are not cut off by HTTP timeouts, and FinanceKit accounts remain untouched.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [x] | P1-S1 | Single-flight lock in `Orchestrator` and FinanceKit no-op tests | budget-server | Agent |
| [x] | P1-S2 | Plaid zero-change `last_synced_at` update and per-item error isolation | budget-server | Agent |
| [x] | P1-S3 | `SyncAccounts` handler error mapping, logging, tests, and HTTP write timeout | budget-server | Agent |
| [x] | — | Exit check passed | — | Human |

## Tasks

### P1-S1 Single-flight lock in `Orchestrator` and FinanceKit no-op tests

- In `internal/sync/orchestrator.go`:
  - Export a sentinel error `ErrSyncInProgress = errors.New("sync already in progress")`.
  - Guard `Orchestrator.Sync` with an atomic flag (`atomic.Bool` with `CompareAndSwap(false, true)` and `defer o.running.Store(false)`). If a sync is already running, return `ErrSyncInProgress` immediately without touching storage or providers.
- In `internal/sync/orchestrator_test.go`:
  - Add a test proving a second concurrent `Sync` call returns `ErrSyncInProgress` while the first is blocked, and that a subsequent call succeeds once the first finishes.
  - Add a test confirming that syncing with empty `accountIDs` when both Plaid and FinanceKit accounts exist invokes `PlaidProvider` and leaves FinanceKit accounts untouched (no DB writes, no error).
  - Add a test confirming that syncing with only a FinanceKit `accountID` succeeds as a no-op without mutating `last_synced_at`.

Acceptance: `go test ./internal/sync/...` passes with `-race` enabled; no behavior change for single sequential Plaid syncs.

### P1-S2 Plaid zero-change `last_synced_at` update and per-item error isolation

- In `internal/sync/providers/plaid.go`:
  - Ensure every linked account on a successfully synced Plaid item gets a `PlaidSync` action in `byAccount` even when `added`, `modified`, `removed`, and `balances` produce no changes for that account, so `executor.Run` still calls `TouchLastSyncedAt` and the web UI reflects the fresh sync timestamp.
  - Isolate errors per Plaid item in `PlaidProvider.Sync`: if `syncItem` fails for one item, record the error (`errors.Join`) and continue syncing the remaining items instead of aborting before earlier items are returned.
  - In `Orchestrator.Sync`, apply any returned `SyncResult` actions before returning a partial provider error, or return `(result, err)` cleanly so healthy items commit even when another item failed.
- In `internal/sync/providers/plaid_test.go` and `internal/sync/orchestrator_test.go`:
  - Add a test for a zero-change Plaid sync verifying an empty `PlaidSync` action is emitted for each linked account on the item.
  - Add a test with two Plaid items where one fails and one succeeds, verifying the healthy item's actions and cursor update are still produced and the failure is returned.

Acceptance: `go test ./internal/sync/...` passes; existing `PlaidProvider` and `PlaidSync` tests stay green.

### P1-S3 `SyncAccounts` handler error mapping, logging, tests, and HTTP write timeout

- In `internal/connecthandlers/v1/account/sync_accounts.go`:
  - Map `errors.Is(err, budgetsync.ErrSyncInProgress)` to `connect.CodeAborted` with a clear message (`"sync already in progress"`).
  - Add timing and non-sensitive structured log fields via `logging.GetLogData(ctx)` (e.g., `syncAccountsMs`, `requestedAccountCount`), keeping financial details out of logs.
- Add `internal/connecthandlers/v1/account/sync_accounts_test.go` covering:
  - Empty `account_ids` (sync-all) succeeds.
  - Specific valid `account_ids` passes parsed UUIDs to `Orchestrator.Sync`.
  - Invalid UUID returns `connect.CodeInvalidArgument`.
  - `ErrSyncInProgress` returns `connect.CodeAborted`.
  - Other orchestrator errors return `connect.CodeInternal`.
- In `api/connect.go`:
  - Increase `http.Server.WriteTimeout` from `30 * time.Second` to `5 * time.Minute` (matching `PlaidProvider.fetchAllPages`'s initial-sync timeout) so valid `SyncAccounts` calls are not terminated mid-sync.
  - Check `budget-stack/Caddyfile` to confirm Caddy does not impose a shorter upstream timeout (note findings in the PR description).

Acceptance: `make format` and `go test ./...` pass; calling `AccountService/SyncAccounts` against `budget-stack` (`make start-local`) succeeds and updates `syncs.last_synced_at` for Plaid accounts without touching FinanceKit accounts.

## Exit check

- Triggering `AccountService/SyncAccounts` with `{}` syncs Plaid accounts and updates their `last_synced_at` even when there are no new transactions.
- FinanceKit accounts are unaffected and their `last_synced_at` does not change.
- Two simultaneous `SyncAccounts` requests result in one completing cleanly and the second returning `Aborted` (`sync already in progress`).
- A slow Plaid sync (>30s, if reproduced) completes without the server closing the connection.
