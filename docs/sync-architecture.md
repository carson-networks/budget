# Sync Architecture

How `budget-server` and the web UI sync external accounts (`Plaid` pull-based vs `FinanceKit` push-based).

```
Web UI (budget)                      budget-server
───────────────                      ─────────────
AccountsView / AccountTable ──RPC──► AccountService.SyncAccounts
AccountTransactionsView                   │
  (Plaid only)                            ▼
                                     Orchestrator (global atomic.Bool lock)
                                          ▲
                                     NewPlaidScheduler (internal/scheduler)
                                          ▲ reload via settings.Notifier
                                     SettingsService ─► instance_settings
                                          │
                                     PlaidProvider ──► Plaid API
                                     FinanceKitProvider (no-op; push-only)
                                          │
                                     SyncPlanner + Executor ─► Postgres
```

## Decisions

### 1. Push vs. pull separation

- **Plaid is pull-based** via `AccountService.SyncAccounts` (`account_ids`, empty means all accounts) and `Orchestrator`. Reusing the existing RPC avoids proto churn.
- **FinanceKit is push-only** from the iOS app via `FinanceKitService` (see [FinanceKit sync](financekit-sync.md)). `FinanceKitProvider` is registered as a no-op so sync-all succeeds without erroring or modifying FinanceKit `last_synced_at`.

### 2. Shared pure `SyncPlanner` and transactional `Executor`

- `internal/sync/planner` (`SyncPlanner.Plan`) is a pure, deterministic planner with zero DB or provider dependencies. Both `PlaidSync` and `FinanceKitSync` normalize provider inputs and delegate to `internal/sync/executor` (`Executor.Run`) inside one transaction.
- **Rules enforced uniformly:**
  - Duplicate `ExternalID`s in a batch collapse last-write-wins in first-seen order.
  - Inserts always set `needs_review = true` and `category_id = nil`.
  - Updates write only changed fields (`Amount`, `Name`, `MerchantName`, `Date`, `Pending`) and never overwrite user-assigned `category_id` or `needs_review`.
  - Rejected transactions and `DeletedIDs` delete both transaction and link rows (idempotent no-op if unknown).
  - Balances only apply when `as_of >= syncs.balance_as_of`.
  - `Executor.Run` always calls `TouchLastSyncedAt`, even on zero-change syncs. `PlaidProvider` seeds an empty `PlaidSync` per linked account on every healthy item so zero-change syncs still refresh `last_synced_at`.

### 3. Single-flight locking in `Orchestrator`

- `budget-server` runs as a single container, so `Orchestrator.Sync` uses a global non-blocking `atomic.Bool` (`CompareAndSwap`) instead of DB/distributed locks.
- Concurrent calls return `ErrSyncInProgress`:
  - `AccountService.SyncAccounts` maps it to `connect.CodeAborted` (`"sync already in progress"`).
  - `NewPlaidScheduler` wraps it with `scheduler.ErrSkipped` so the scheduler logs a skip at `Info` without treating it as a failure.

### 4. Per-item error isolation and HTTP timeouts

- `PlaidProvider.Sync` isolates failures per Plaid item: healthy items commit their transactions, balances, and cursor updates; item errors are combined via `errors.Join` and returned so failures are still logged and surfaced.
- `PlaidProvider.fetchAllPages` budgets 5 minutes for initial cursor syncs (`maxPages = 1000`). `api/connect.go` sets `http.Server.WriteTimeout = 5 * time.Minute` to match.

### 5. Generic in-process scheduler and graceful shutdown

- `internal/scheduler` provides a reusable timer loop (`scheduler.Scheduler`) driven by `LoadSchedule`, `Run`, and a `Changes` channel—no external cron container or third-party scheduler library.
- `sync.NewPlaidScheduler` wraps it for `"sync:plaid"`: on each tick, it lists `SyncType_Plaid` accounts via `syncReader.ListByType` and calls `Orchestrator.Sync` with those IDs.
- Behavior:
  - Does not run on startup; the first tick fires one `Interval` after start or after the last settings change.
  - Reloads schedule live when `settings.Notifier` signals; changing settings restarts the wait timer immediately.
  - Retries after 1 minute on load errors or invalid enabled schedules (`Interval <= 0 || Timeout <= 0`).
  - Each run uses `context.WithTimeout(ctx, schedule.Timeout)` so per-run timeouts log as job errors while parent `ctx` cancellation logs a clean shutdown.
- `main.go` binds `SIGINT`/`SIGTERM` via `signal.NotifyContext`, shuts down HTTP (`15s` drain in `api/connect.go`), cancels the scheduler context, waits for in-flight scheduled syncs (`wg.Wait()`), and then stops the operator (`op.Stop()`).

### 6. Web UI sync controls and state ownership

- Sync eligibility lives in pure helpers in `src/models/account.ts`:
  - `canTriggerSync` returns `true` only for `AccountIntegration.Plaid` (controls header Sync button, per-row refresh icon in `AccountTable`, and Sync button in `AccountTransactionsView`).
  - `showsLastSyncedAt` returns `true` for `Plaid` and `FinanceKit`.
  - The 48-hour stale warning (`isFinanceKitSyncStale`) stays scoped to `FinanceKit` accounts.
- `accountMutations.sync` (`src/queries/accounts.ts`) calls `accountClient.syncAccounts` and uses `invalidatesOnSettled(accountQueries.all(), transactionQueries.all())` to refresh balances, `lastSyncedAt`, transactions, and budget totals with no Zustand mirroring.
