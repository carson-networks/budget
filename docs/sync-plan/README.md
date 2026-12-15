# Pull-based sync: UI button and automatic schedule

Status: in progress

## Goal

Let the user trigger an on-demand sync for pull-based bank accounts (Plaid) directly from the web UI, and run automatic time-based syncs in `budget-server` on a configurable interval. FinanceKit accounts are push-based from the iOS app and are explicitly excluded from on-demand and scheduled server syncs.

```
┌──────────── Web UI (budget) ───────────┐         ┌────────────── home server ──────────────┐
│ AccountsView: [Sync] + per-row sync    │ Connect │             budget-server               │
│ AccountTransactionsView: [Sync]        ├────────►│ AccountService.SyncAccounts             │
│ (Plaid only; hidden for FinanceKit &   │  /api   │        │                                │
│  Manual accounts)                      │         │        ▼                                │
└────────────────────────────────────────┘         │  Sync Orchestrator (single-flight lock) │
                                                   │        ▲                                │
                                                   │  Sync Scheduler (time.Ticker goroutine) │
                                                   │        │                                │
                                                   │  PlaidProvider  ──► Plaid API           │
                                                   │  FinanceKitProvider (no-op; push-only)  │
                                                   │        │                                │
                                                   │     Postgres                            │
                                                   └─────────────────────────────────────────┘
```

## How it works for the user

1. On the **Accounts** page, a **Sync** button in the header syncs all pull-based (Plaid) accounts, and each Plaid account row has a per-account sync icon button.
2. On a Plaid account's **Transactions** page, a **Sync** button in the header syncs that account.
3. Manual accounts and Apple Wallet (FinanceKit) accounts do not show sync buttons; FinanceKit continues to sync on its own schedule from the iPhone app.
4. While a sync is running, the button shows a spinner and prevents duplicate clicks; when it finishes, accounts, balances, last-synced timestamps, and transactions refresh automatically.
5. In the background, `budget-server` runs the same sync on a fixed interval (`SYNC_INTERVAL`, e.g. every 6 hours) without requiring anyone to open the web UI.

## Components

| Piece | Repo | Role |
|---|---|---|
| `AccountService.SyncAccounts`, `Orchestrator`, `PlaidProvider`, `Scheduler` | `budget-server` | Single-flight sync locking, reliable `last_synced_at` updates, per-item error isolation, HTTP timeout safety, and background interval ticker with graceful shutdown |
| Web UI (`src/queries/accounts.ts`, `AccountsView`, `AccountTable`, `AccountTransactionsView`) | `budget` | `accountMutations.sync`, Plaid-only sync buttons, loading/error feedback, and `Last synced` display for Plaid accounts |
| Local stack, production compose | `budget-stack`, `infra-prod` | `SYNC_INTERVAL` configuration and release version bumps |

## Design decisions

Numbered so tasks can refer to them.

1. **Reuse `AccountService.SyncAccounts` without proto changes.** `account.v1.AccountService/SyncAccounts` (taking `repeated string account_ids`, empty meaning all accounts) already exists on both `budget-server` and the generated web client (`src/connectRPC/gen/account/v1/account_pb.ts`). No `.proto` edits or `buf` regeneration are required.
2. **FinanceKit is push-only and excluded from on-demand and scheduled syncs.** `FinanceKitProvider` stays a no-op on the server, so sync-all (`account_ids` empty) safely skips FinanceKit accounts without erroring or mutating their `last_synced_at`. In the web UI, sync controls are gated by a pure `canTriggerSync(account)` helper that returns `true` only for `AccountIntegration.Plaid`.
3. **In-process single-flight lock on `Orchestrator`.** `budget-server` runs as a single container, so a non-blocking mutex (`TryLock` / `atomic.Bool`) in `Orchestrator` prevents overlapping manual UI syncs and scheduled ticks without extra DB tables or distributed locks. Concurrent callers receive `ErrSyncInProgress`: the RPC maps it to `CodeAborted` (so the UI can display a friendly message) and the scheduler logs and skips the tick.
4. **Always touch `last_synced_at` for synced Plaid accounts.** Even when a Plaid sync returns zero new, modified, or removed transactions, every linked account in a successfully synced Plaid item updates `syncs.last_synced_at` so the UI visibly confirms the sync ran.
5. **Per-item error isolation in `PlaidProvider`.** If one Plaid item fails (for example, expired bank credentials), remaining Plaid items still sync and commit; errors are joined and returned so the failure is still logged and surfaced.
6. **Raise HTTP write timeout for long Plaid syncs.** `PlaidProvider.fetchAllPages` budgets up to 5 minutes for an initial cursor sync, whereas `api/connect.go` currently sets `WriteTimeout: 30 * time.Second`. Extending the server write timeout (or per-handler deadline) prevents valid syncs from being cut off mid-flight.
7. **Simple Go `time.Ticker` scheduler in `budget-server`.** Automatic syncing is configured via environment variables (`SYNC_INTERVAL`, `SYNC_ON_START`, `SYNC_TIMEOUT`) with no external cron container or third-party scheduler library. `SYNC_INTERVAL=0` disables automatic syncing (the default in local `budget-stack` so dev environments do not poll Plaid unexpectedly).
8. **Graceful shutdown in `main.go`.** Signal handling (`SIGINT`/`SIGTERM`) cancels the scheduler context and drains both the HTTP server and any in-flight scheduled sync cleanly so a deploy does not interrupt a Plaid cursor commit.
9. **Web state follows `spec/arch.md` split ownership.** Syncing is a TanStack Query mutation (`accountMutations.sync`) that invalidates `accountQueries.all()` and `transactionQueries.all()` on settle, refreshing accounts, balances, transaction lists, and budget totals with no Zustand mirroring.

## Phases

Phases are numbered in the order they are checked. Server and web tracks can run in parallel (see [Parallel work](#parallel-work)). Each phase ends with a release and deploy, which is implied and not listed as a task.

| Done | # | Phase | Outcome |
|---|---|---|---|
| [x] | 1 | [Server sync readiness](phase-1-server-sync-readiness.md) | `SyncAccounts` is safe under concurrent calls, handles long Plaid syncs, isolates per-item failures, updates `last_synced_at` even on zero-change syncs, and leaves FinanceKit untouched |
| [ ] | 2 | [Web UI sync button](phase-2-web-ui-sync-button.md) | Users can sync all Plaid accounts or a single Plaid account from the web UI and see updated `Last synced` times; FinanceKit and Manual accounts show no sync controls |
| [ ] | 3 | [Automatic scheduled sync](phase-3-automatic-scheduled-sync.md) | `budget-server` automatically syncs pull-based accounts on `SYNC_INTERVAL` with graceful shutdown and stack configuration |
| [ ] | 4 | [Hardening and follow-ups](phase-4-hardening.md) | Production soak check confirms unattended scheduled + manual syncs behave cleanly, with future enhancements tracked |

## Parallel work

Because `SyncAccounts` is already in the proto and generated web client, Phase 2 (Web UI) can be built and unit-tested in parallel with Phase 1 (Server readiness). Phase 2's exit check and Phase 3 both build on Phase 1.

```mermaid
flowchart TD
  subgraph Server["budget-server"]
    P1[Phase 1: server sync readiness] --> P3[Phase 3: automatic scheduled sync]
  end
  subgraph Web["Web UI"]
    P2[Phase 2: web UI sync button]
  end
  subgraph Stack["budget-stack / infra-prod"]
    X3[Phase 3: compose & prod env config]
  end
  P1 -. exit check .-> P2
  P3 --> X3
  P2 & X3 --> P4[Phase 4: hardening]
```

- **Phase 2 does not wait on a proto release.** `accountClient.syncAccounts` is already generated in `budget`.
- **Phase 3 depends on Phase 1** so the scheduler inherits single-flight locking, per-item error isolation, and reliable `last_synced_at` updates.
- **Within one repo, tasks go one at a time** in the order each phase's progress table lists them.

Each phase file opens with a progress table listing its tasks and a **Depends on** line. Rows are ticked as tasks are confirmed done (see [Working rules](working-rules.md)), and the phase is ticked here when its exit check has passed.

Supporting files:

- [Working rules](working-rules.md): rules the implementing agent must follow in every task.

## Risks

| Risk | Mitigation |
|---|---|
| Clicking Sync while a scheduled sync is running causes duplicate Plaid calls | Single-flight lock in `Orchestrator` returns `ErrSyncInProgress` (`CodeAborted` on RPC; skipped quietly by scheduler). |
| Long Plaid sync exceeds HTTP or proxy timeout | Raise `WriteTimeout` in `budget-server/api/connect.go` and verify Caddy proxy timeouts in `budget-stack`. |
| One broken Plaid item (e.g. re-auth needed) blocks other bank accounts from syncing | Per-item error isolation in `PlaidProvider.Sync` commits healthy items and returns joined errors for failed ones. |
| Local dev stack unexpectedly polls Plaid on a timer | `SYNC_INTERVAL` defaults to `0` (disabled) in `budget-stack/compose.yaml`; enabled explicitly in production. |
| Container restart mid-sync interrupts a Plaid cursor update | `SIGINT`/`SIGTERM` graceful shutdown waits for the in-flight sync transaction to finish before exiting. |
| FinanceKit account accidentally triggered or mutated by server sync | `FinanceKitProvider` remains a no-op with regression tests; UI hides sync buttons for `AccountIntegration.FinanceKit`. |
