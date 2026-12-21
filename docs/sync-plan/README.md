# Pull-based sync: UI button and automatic schedule

Status: in progress

## Goal

Let the user trigger an on-demand sync for pull-based bank accounts (Plaid) directly from the web UI, and run automatic time-based syncs in `budget-server` on schedules chosen in the web UI (a single global schedule in Phase 4, replaced with independent per-provider schedules in Phase 5). The schedule is the first setting stored in a general-purpose settings layer (instance and user scopes) that later features reuse. FinanceKit accounts are push-based from the iOS app and are explicitly excluded from on-demand and scheduled server syncs.

```
┌──────────── Web UI (budget) ───────────┐         ┌────────────── home server ──────────────┐
│ AccountsView: [Sync] + per-row sync    │ Connect │             budget-server               │
│ AccountTransactionsView: [Sync]        ├────────►│ AccountService.SyncAccounts             │
│ (Plaid only; hidden for FinanceKit &   │  /api   │        │                                │
│  Manual accounts)                      │         │        ▼                                │
│ Settings: per-provider Automatic       │         │  Sync Orchestrator (per-provider lock)  │
│  sync (on/off, interval, timeout)      │         │        ▲                                │
└────────────────────────────────────────┘         │  Sync Scheduler (per-provider timers)   │
                                                   │        ▲ reload on change               │
                                                   │  SettingsService ─► instance_settings   │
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
5. On the **Settings** page (account menu → **Settings**), **Automatic sync** shows a subsection for each pull-based sync provider (starting with **Plaid**, with no global sync fields in Phase 5) to turn scheduled syncing on or off and set its interval in minutes (for example 360 minutes for every 6 hours) and timeout. Each provider defaults to off until someone turns it on.
6. In the background, `budget-server` runs an independent timer per pull-based sync provider without requiring anyone to open the web UI, and picks up changes to one provider's setting without restarting or resetting another provider's timer.

## Components

| Piece | Repo | Role |
|---|---|---|
| `AccountService.SyncAccounts`, `Orchestrator`, `PlaidProvider`, `Scheduler` | `budget-server` | Single-flight sync locking, reliable `last_synced_at` updates, per-item error isolation, HTTP timeout safety, and a settings-driven background scheduler with graceful shutdown |
| `instance_settings` / `user_settings` tables, `internal/settings`, `SettingsService` | `budget-server` | General-purpose typed settings in two scopes, change notification, and the `sync` namespace |
| Web UI (`src/queries/accounts.ts`, `src/queries/settings.ts`, `AccountsView`, `AccountTable`, `AccountTransactionsView`, `SettingsView`) | `budget` | `accountMutations.sync`, Plaid-only sync buttons, loading/error feedback, `Last synced` display for Plaid accounts, and the Settings page |
| Local stack, production compose | `budget-stack`, `infra-prod` | Release version bumps |

## Design decisions

Numbered so tasks can refer to them.

1. **Reuse `AccountService.SyncAccounts` without proto changes.** `account.v1.AccountService/SyncAccounts` (taking `repeated string account_ids`, empty meaning all accounts) already exists on both `budget-server` and the generated web client (`src/connectRPC/gen/account/v1/account_pb.ts`). No `.proto` edits or `buf` regeneration are required.
2. **FinanceKit is push-only and excluded from on-demand and scheduled syncs.** `FinanceKitProvider` stays a no-op on the server, so sync-all (`account_ids` empty) safely skips FinanceKit accounts without erroring or mutating their `last_synced_at`. In the web UI, sync controls are gated by a pure `canTriggerSync(account)` helper that returns `true` only for `AccountIntegration.Plaid`.
3. **In-process single-flight lock on `Orchestrator`.** `budget-server` runs as a single container, so a non-blocking mutex (`TryLock` / `atomic.Bool`) in `Orchestrator` prevents overlapping manual UI syncs and scheduled ticks without extra DB tables or distributed locks. Concurrent callers receive `ErrSyncInProgress`: the RPC maps it to `CodeAborted` (so the UI can display a friendly message) and the scheduler logs and skips the tick.
4. **Always touch `last_synced_at` for synced Plaid accounts.** Even when a Plaid sync returns zero new, modified, or removed transactions, every linked account in a successfully synced Plaid item updates `syncs.last_synced_at` so the UI visibly confirms the sync ran.
5. **Per-item error isolation in `PlaidProvider`.** If one Plaid item fails (for example, expired bank credentials), remaining Plaid items still sync and commit; errors are joined and returned so the failure is still logged and surfaced.
6. **Raise HTTP write timeout for long Plaid syncs.** `PlaidProvider.fetchAllPages` budgets up to 5 minutes for an initial cursor sync, whereas `api/connect.go` currently sets `WriteTimeout: 30 * time.Second`. Extending the server write timeout (or per-handler deadline) prevents valid syncs from being cut off mid-flight.
7. **Simple in-process scheduler in `budget-server`, driven by stored settings.** A timer goroutine reads the `sync` instance settings (`enabled`, `interval_minutes`, `timeout_minutes`), with no external cron container or third-party scheduler library. Every scheduler input is a persisted setting; there are no `SYNC_*` environment variables. Automatic sync defaults to off in code, so a fresh local stack never polls Plaid.
8. **Graceful shutdown in `main.go`.** Signal handling (`SIGINT`/`SIGTERM`) cancels the scheduler context and drains both the HTTP server and any in-flight scheduled sync cleanly so a deploy does not interrupt a Plaid cursor commit.
9. **Web state follows `spec/arch.md` split ownership.** Syncing is a TanStack Query mutation (`accountMutations.sync`) that invalidates `accountQueries.all()` and `transactionQueries.all()` on settle, refreshing accounts, balances, transaction lists, and budget totals with no Zustand mirroring. Server settings are likewise TanStack Query data (`settingsQueries`), never copied into Zustand.
10. **General-purpose settings in Postgres, not sync-specific config.** Settings that the server acts on, or that must follow the user across devices, live in Postgres so they can be changed from the web UI and survive restarts. Purely local UI preferences (such as the color scheme) stay in `localStorage` via Zustand.
11. **Two scopes in two tables.** `instance_settings` (keyed by `namespace`) holds settings that apply to everyone on the server; `user_settings` (keyed by `user_id, namespace`) holds per-user settings. Separate tables keep primary keys simple (no nullable `user_id`) and let user rows cascade on user deletion. Each namespace belongs to exactly one scope, and user settings never override instance settings. No users table exists yet: `user_settings.user_id` gets its foreign key when `users` is added, and user-settings RPCs wait until requests carry a user identity.
12. **One JSONB document per namespace, typed in Go.** Each namespace is a Go struct with defaults and validation, decoded over its defaults so new fields need no migration. Scope is enforced at compile time through separate `InstanceNamespace` / `UserNamespace` interfaces.
13. **Settings changes apply without a restart.** Saves go through the operator; after commit, an in-process `Notifier` wakes subscribers (the scheduler), which reload the namespace. `budget-server` is a single process, so no cross-process notification is needed.
14. **One settings proto service.** `settings.v1.SettingsService` returns every instance namespace in one `InstanceSettings` message and updates one namespace at a time through a `oneof`, so adding a namespace adds a message and a `oneof` case, not new RPCs.
15. **Per-provider schedules in Phase 5 (no DB migration).** Phase 5 replaces the single global sync schedule with per-provider settings keyed by pull-based sync provider (starting with `plaid`) inside the existing `"sync"` JSONB document in `instance_settings`, with no DB migration or data migration (sync settings are not yet deployed to production). Breaking proto and settings-shape changes are explicitly approved. `Orchestrator` moves from a global lock to a per-provider in-flight set keyed by `syncstore.SyncType` so different pull providers can sync concurrently while overlapping syncs for the same provider still return `ErrSyncInProgress`, and `Scheduler` becomes a manager running one child `*scheduler.Scheduler` goroutine per pull provider (currently `sync:plaid`) so updating one provider never resets another's timer.

## Phases

Phases are numbered in the order they are checked. Server and web tracks can run in parallel (see [Parallel work](#parallel-work)). Each phase ends with a release and deploy, which is implied and not listed as a task.

| Done | # | Phase | Outcome |
|---|---|---|---|
| [x] | 1 | [Server sync readiness](phase-1-server-sync-readiness.md) | `SyncAccounts` is safe under concurrent calls, handles long Plaid syncs, isolates per-item failures, updates `last_synced_at` even on zero-change syncs, and leaves FinanceKit untouched |
| [ ] | 2 | [Web UI sync button](phase-2-web-ui-sync-button.md) | Users can sync all Plaid accounts or a single Plaid account from the web UI and see updated `Last synced` times; FinanceKit and Manual accounts show no sync controls |
| [ ] | 3 | [Settings foundation](phase-3-settings-foundation.md) | Instance and user settings persist in Postgres through a general-purpose typed layer, with `settings.v1.SettingsService` serving the first namespace (`sync`) |
| [-] | 4 | [Automatic scheduled sync](phase-4-automatic-scheduled-sync.md) | Server scheduler (`P4-S1`/`P4-S2`) and client groundwork (`P4-W1`) merged; `P4-W2`, `P4-H1`, and exit check superseded by Phase 5 |
| [ ] | 5 | [Per-provider sync schedules](phase-5-per-provider-sync.md) | Each pull-based sync provider (starting with Plaid) has its own automatic sync toggle, interval, and timeout under Settings → Automatic sync, running on independent schedulers with per-provider locking |

## Parallel work

Because `SyncAccounts` is already in the proto and generated web client, Phase 2 (Web UI) can be built and unit-tested in parallel with Phase 1 (Server readiness). Phase 3 (settings foundation) depends on neither and can start at any time. Phase 2's exit check and Phase 4 build on Phase 1, and Phase 4 also builds on Phase 3. Phase 5 builds on Phase 4's server scheduler and `P4-W1`, superseding `P4-W2`, `P4-H1`, and the Phase 4 exit check.

```mermaid
flowchart TD
  subgraph Server["budget-server"]
    P1[Phase 1: server sync readiness]
    P3[Phase 3: settings foundation]
    P4S[Phase 4: scheduler and graceful shutdown]
    P5S[Phase 5: per-provider lock and scheduler manager]
  end
  subgraph Web["Web UI"]
    P2[Phase 2: web UI sync button]
    P4W[Phase 4: settings client and queries]
    P5W[Phase 5: per-provider Settings UI]
  end
  P1 -. exit check .-> P2
  P1 --> P4S
  P3 --> P4S
  P3 -- release with settings.v1 --> P4W
  P4S --> P5S
  P4W --> P5W
  P5S -- release with updated settings.v1 --> P5W
```

- **Phase 2 does not wait on a proto release.** `accountClient.syncAccounts` is already generated in `budget`.
- **Phase 3 is independent groundwork.** Settings storage is not sync-specific, so it ships and is released on its own before anything depends on it.
- **Phase 4 depends on Phases 1 and 3** so the scheduler inherits single-flight locking, per-item error isolation, and reliable `last_synced_at` updates, and reads the stored `sync` settings.
- **Phase 4's web tasks wait on the Phase 3 release.** `buf.gen.yaml` in `budget` generates the `settings.v1` client from a `budget-server` tag.
- **Phase 5's web tasks wait on the Phase 5 `budget-server` release tag** containing the updated `settings.v1` proto.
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
| Local dev stack unexpectedly polls Plaid on a timer | Automatic sync defaults to off in code (`DefaultSyncSettings`); a fresh database has no `sync` row, so it only runs after someone turns it on in that environment's Settings page. |
| A bad settings value hammers Plaid or breaks the scheduler | `actions.UpdateSyncSettings` enforces at least a 60-minute interval on every save; the scheduler logs and retries if settings cannot be loaded. |
| Stored JSON drifts from the Go struct across releases | Documents decode over code defaults and ignore unknown fields, so adding, removing, or rolling back fields needs no migration. |
| `user_settings` rows have no user to belong to | No user-settings RPC exists until requests carry a user identity; the `users` migration adds the foreign key. |
| Container restart mid-sync interrupts a Plaid cursor update | `SIGINT`/`SIGTERM` graceful shutdown waits for the in-flight sync transaction to finish before exiting. |
| FinanceKit account accidentally triggered or mutated by server sync | `FinanceKitProvider` remains a no-op with regression tests; UI hides sync buttons for `AccountIntegration.FinanceKit`. |
| Two pull providers ticking simultaneously collide on a global lock | Per-provider locking in `Orchestrator` lets different pull providers sync concurrently while still rejecting overlapping syncs for the same provider with `ErrSyncInProgress`. |
| Adding a new pull provider resets Plaid's countdown timer | Each provider runs its own child `*scheduler.Scheduler`; the manager only signals a provider's child when that provider's settings actually change. |
| Unsupported provider sent to `UpdateInstanceSettings` | `provider` `oneof` dispatch and `actions.UpdateSyncSettings` validate against supported pull providers (`SyncProviderPlaid`) and reject missing or unsupported values. |
