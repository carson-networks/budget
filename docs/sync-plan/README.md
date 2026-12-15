# Pull-based sync: UI button, automatic schedule & sync log

Status: in progress

## Goal

Let the user trigger an on-demand sync for pull-based bank accounts (Plaid) directly from the web UI, configure automatic time-based syncs in `budget-server` from the web UI (persisted in Postgres with live reload — no environment variables or container restarts required), and inspect a unified sync log of all pull (Plaid) and push (FinanceKit) runs. FinanceKit accounts are push-based from the iOS app and are explicitly excluded from on-demand and scheduled server syncs.

```
┌──────────── Web UI (budget) ───────────┐         ┌────────────── home server ──────────────┐
│ AccountsView: [Sync] + per-row sync    │ Connect │             budget-server               │
│ AccountTransactionsView: [Sync]        ├────────►│ AccountService.SyncAccounts             │
│ SyncView (/sync): schedule & sync log  │  /api   │ SettingsService + SyncService           │
│ (Sync buttons Plaid-only; hidden for   │         │        │                                │
│  FinanceKit & Manual accounts)         │         │        ▼                                │
└────────────────────────────────────────┘         │  Sync Orchestrator (single-flight lock) │
                                                   │        ▲                                │
                                                   │  Sync Scheduler (live-reloaded ticker)  │
                                                   │        │                                │
                                                   │  PlaidProvider  ──► Plaid API           │
                                                   │  FinanceKitProvider (no-op; push-only)  │
                                                   │        │                                │
                                                   │     Postgres (user_settings, sync_logs) │
                                                   └─────────────────────────────────────────┘
```

## How it works for the user

1. On the **Accounts** page, a **Sync** button in the header syncs all pull-based (Plaid) accounts, and each Plaid account row has a per-account sync icon button.
2. On a Plaid account's **Transactions** page, a **Sync** button in the header syncs that account.
3. Manual accounts and Apple Wallet (FinanceKit) accounts do not show sync buttons; FinanceKit continues to sync on its own schedule from the iPhone app.
4. While a sync is running, the button shows a spinner and prevents duplicate clicks; when it finishes, accounts, balances, last-synced timestamps, and transactions refresh automatically.
5. On the **Sync** page (`/sync`), the user sets the automatic pull-sync frequency (default: disabled, so local dev stays quiet with no env vars), which takes effect immediately in `budget-server` without a restart, and can inspect a unified **Sync log** of all Plaid pull runs and FinanceKit iOS push runs.

## Components

| Piece | Repo | Role |
|---|---|---|
| `AccountService.SyncAccounts`, `Orchestrator`, `PlaidProvider`, `Scheduler`, `SettingsService`, `SyncService`, `user_settings`, `sync_logs` | `budget-server` | Single-flight sync locking, reliable `last_synced_at` updates, per-item error isolation, HTTP timeout safety, DB-backed settings & live-reloaded background scheduler with graceful shutdown, and unified push/pull sync logging |
| Web UI (`src/queries/accounts.ts`, `src/queries/settings.ts`, `src/queries/sync.ts`, `AccountsView`, `AccountTable`, `AccountTransactionsView`, `SyncView`) | `budget` | `accountMutations.sync`, Plaid-only sync buttons, `Last synced` display, and `/sync` settings + unified sync log page |
| Local stack, production compose | `budget-stack`, `infra-prod` | Local builds (`make start-local`) and release version bumps |

## Design decisions

Numbered so tasks can refer to them.

1. **Reuse `AccountService.SyncAccounts` without proto changes for Phases 1–2.** `account.v1.AccountService/SyncAccounts` (taking `repeated string account_ids`, empty meaning all accounts) already exists on both `budget-server` and the generated web client (`src/connectRPC/gen/account/v1/account_pb.ts`). Phase 3 introduces `settings.v1.SettingsService` (generic user settings) and `sync.v1.SyncService` (sync logs).
2. **FinanceKit is push-only and excluded from on-demand and scheduled syncs.** `FinanceKitProvider` stays a no-op on the server, so sync-all (`account_ids` empty) safely skips FinanceKit accounts without erroring or mutating their `last_synced_at`. In the web UI, sync controls are gated by a pure `canTriggerSync(account)` helper that returns `true` only for `AccountIntegration.Plaid`.
3. **In-process single-flight lock on `Orchestrator`.** `budget-server` runs as a single container, so a non-blocking mutex (`TryLock` / `atomic.Bool`) in `Orchestrator` prevents overlapping manual UI syncs and scheduled ticks without extra DB locks. Concurrent callers receive `ErrSyncInProgress`: the RPC maps it to `CodeAborted` (so the UI can display a friendly message) and the scheduler logs and skips the tick.
4. **Always touch `last_synced_at` for synced Plaid accounts.** Even when a Plaid sync returns zero new, modified, or removed transactions, every linked account in a successfully synced Plaid item updates `syncs.last_synced_at` so the UI visibly confirms the sync ran.
5. **Per-item error isolation in `PlaidProvider`.** If one Plaid item fails (for example, expired bank credentials), remaining Plaid items still sync and commit; errors are joined and returned so the failure is still logged and surfaced.
6. **Raise HTTP write timeout for long Plaid syncs.** `PlaidProvider.fetchAllPages` budgets up to 5 minutes for an initial cursor sync, whereas `api/connect.go` previously set `WriteTimeout: 30 * time.Second`. Extending the server write timeout prevents valid syncs from being cut off mid-flight.
7. **DB-backed settings (`user_settings`) + live-reloaded Go `time.Ticker` scheduler — no env vars.** Automatic syncing is configured via the web UI and persisted in a `user_settings` table (`user_id TEXT PRIMARY KEY DEFAULT ''`, `settings JSONB NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(settings) = 'object')`, `updated_at TIMESTAMPTZ`), with `user_id = ""` until multi-user support exists. A private persistence struct (with `schema_version`) in the storage layer encodes/decodes the JSONB document and maps to a separate public Go/API model. `UpdateSettings` uses optional section fields and merges only provided top-level sections atomically (`settings || EXCLUDED.settings`) so future settings pages cannot clobber each other. Unset sync frequency defaults to disabled (`0`) so local dev environments do not poll Plaid unexpectedly. Updating the frequency writes to Postgres and updates the running `Scheduler` live via `SetInterval` without restarting `budget-server` or editing compose env vars.
8. **Unified push + pull `sync_logs` history.** Every Plaid pull run (scheduled or manual, including skipped/failed) and every FinanceKit iOS push run records a row in `sync_logs` with timestamps, duration, direction, provider, trigger, account ID, status, counts, and sanitized error summary — never financial details.
9. **Graceful shutdown in `main.go`.** Signal handling (`SIGINT`/`SIGTERM`) cancels the scheduler context and drains both the HTTP server and any in-flight scheduled sync cleanly so a deploy does not interrupt a Plaid cursor commit.
10. **Web state follows `spec/arch.md` split ownership.** Syncing, settings, and sync logs use TanStack Query (`src/queries/accounts.ts`, `src/queries/settings.ts`, `src/queries/sync.ts`), invalidating affected queries on settle with no Zustand mirroring.

## Phases

Phases are numbered in the order they are checked. Server and web tracks can run in parallel (see [Parallel work](#parallel-work)). Each phase ends with a release and deploy, which is implied and not listed as a task.

| Done | # | Phase | Outcome |
|---|---|---|---|
| [x] | 1 | [Server sync readiness](phase-1-server-sync-readiness.md) | `SyncAccounts` is safe under concurrent calls, handles long Plaid syncs, isolates per-item failures, updates `last_synced_at` even on zero-change syncs, and leaves FinanceKit untouched |
| [ ] | 2 | [Web UI sync button](phase-2-web-ui-sync-button.md) | Users can sync all Plaid accounts or a single Plaid account from the web UI and see updated `Last synced` times; FinanceKit and Manual accounts show no sync controls |
| [ ] | 3 | [Scheduled sync, settings & sync log](phase-3-scheduled-sync-settings-and-log.md) | `budget-server` stores settings in Postgres (`user_settings`), runs a live-reloaded automatic pull scheduler with graceful shutdown, records unified push/pull history (`sync_logs`), and exposes a `/sync` UI for schedule settings and sync logs |
| [ ] | 4 | [Hardening and follow-ups](phase-4-hardening.md) | Production soak check confirms unattended scheduled + manual syncs behave cleanly, with future enhancements tracked |

## Parallel work

Because `SyncAccounts` is already in the proto and generated web client, Phase 2 (Web UI) can be built and unit-tested in parallel with Phase 1 (Server readiness). Phase 2's exit check and Phase 3 both build on Phase 1.

```mermaid
flowchart TD
  subgraph Server["budget-server"]
    P1[Phase 1: server sync readiness] --> P3S[Phase 3 server: settings, scheduler, sync logs & RPC]
  end
  subgraph Web["Web UI"]
    P2[Phase 2: web UI sync button]
    P3W[Phase 3 web: /sync settings & log UI]
  end
  P1 -. exit check .-> P2
  P2 --> P3W
  P3S -. proto release .-> P3W
  P3W --> P4[Phase 4: hardening]
```

- **Phase 2 does not wait on a proto release.** `accountClient.syncAccounts` is already generated in `budget`.
- **Phase 3 server tasks depend on Phase 1** so the scheduler inherits single-flight locking, per-item error isolation, and reliable `last_synced_at` updates.
- **Phase 3 web tasks depend on the Phase 3 server proto release** (`settings.v1.SettingsService` and `sync.v1.SyncService`).
- **Within one repo, tasks go one at a time** in the order each phase's progress table lists them.

Each phase file opens with a progress table listing its tasks and a **Depends on** line. Rows are ticked as tasks are confirmed done (see [Working rules](working-rules.md)), and the phase is ticked here when its exit check has passed.

Supporting files:

- [Working rules](working-rules.md): rules the implementing agent must follow in every task.

## Risks

| Risk | Mitigation |
|---|---|
| Clicking Sync while a scheduled sync is running causes duplicate Plaid calls | Single-flight lock in `Orchestrator` returns `ErrSyncInProgress` (`CodeAborted` on RPC; skipped quietly by scheduler and logged as `skipped`). |
| Long Plaid sync exceeds HTTP or proxy timeout | Raise `WriteTimeout` in `budget-server/api/connect.go` and verify Caddy proxy timeouts in `budget-stack`. |
| One broken Plaid item (e.g. re-auth needed) blocks other bank accounts from syncing | Per-item error isolation in `PlaidProvider.Sync` commits healthy items and returns joined errors for failed ones. |
| Local dev stack unexpectedly polls Plaid on a timer | Unset sync interval in `user_settings` defaults to `0` (disabled) with no env vars required; enabled explicitly via the `/sync` UI in production. |
| Container restart mid-sync interrupts a Plaid cursor update | `SIGINT`/`SIGTERM` graceful shutdown waits for the in-flight sync transaction to finish before exiting. |
| FinanceKit account accidentally triggered or mutated by server sync | `FinanceKitProvider` remains a no-op with regression tests; UI hides sync buttons for `AccountIntegration.FinanceKit`; FinanceKit push logging is additive only. |
