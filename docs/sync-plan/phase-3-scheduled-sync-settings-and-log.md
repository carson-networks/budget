# Phase 3: scheduled sync, settings & sync log

[Overview](README.md) · [Working rules](working-rules.md) · Previous: [Phase 2](phase-2-web-ui-sync-button.md) · Next: [Phase 4](phase-4-hardening.md)

Read the working rules before starting any task here.

**Depends on:** Phase 1 (`budget-server` single-flight lock, error isolation, and `last_synced_at` updates). Web tasks (`P3-W1`, `P3-W2`) also depend on Phase 2 and the `P3-S2` proto release.

**Outcome:** `budget-server` persists settings in a Postgres `user_settings` table (no env vars needed), automatically syncs pull-based (Plaid) accounts on the configured interval with live reload and graceful shutdown, records every pull (Plaid) and push (FinanceKit) run in `sync_logs`, and exposes a `/sync` web UI to adjust the sync frequency and inspect the unified sync log.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [ ] | P3-S1 | DB migrations & Bob storage layer for `user_settings` and `sync_logs` | budget-server | Agent |
| [ ] | P3-S2 | Protobuf `settings.v1.SettingsService` (`GetSettings`, `UpdateSettings`) & `sync.v1.SyncService` (`ListSyncLogs`) | budget-server | Agent |
| [ ] | P3-S3 | Background `Scheduler` with live `SetInterval` and graceful shutdown | budget-server | Agent |
| [ ] | P3-S4 | Record sync log entries for Plaid pull syncs (`Orchestrator`) and FinanceKit push syncs (`PushChanges`) | budget-server | Agent |
| [ ] | P3-S5 | Connect handlers for `SettingsService` & `SyncService` and wiring in `api/connect.go` / `main.go` | budget-server | Agent |
| [ ] | P3-W1 | Regenerate web Connect clients & add `src/queries/settings.ts` and `src/queries/sync.ts` | budget | Agent |
| [ ] | P3-W2 | Sync settings & Sync log page in web UI (frequency control + push/pull log table) | budget | Agent |
| [ ] | — | Exit check passed | — | Human |

## Design notes

- **Postgres `user_settings` table with JSONB document (no env vars):** Stores all user settings in a single JSONB column keyed by `user_id`:
  - `user_id TEXT PRIMARY KEY DEFAULT ''` (empty string `""` for now since the app is single-user; ready for real user IDs later)
  - `settings JSONB NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(settings) = 'object')`
  - `updated_at TIMESTAMPTZ NOT NULL DEFAULT now()`
  - **Persistence vs. public model separation:** Inside `internal/storage/settings/`, an unexported persistence struct (e.g. `persistedSettings`, including a `schema_version` field for future migrations) handles JSONB encoding/decoding and stays private to the storage layer. The storage layer maps it to/from a public Go domain model (`UserSettings`, containing `SyncSettings`), which Connect handlers in turn map to/from the public `settings.v1` protobuf messages.
  - **Section-partial updates (`SettingsService`):** `settings.v1.SettingsService` (`GetSettings`, `UpdateSettings`) owns reading/updating `UserSettings` (with a nested `SyncSettings` section now, and room for future settings sections without new services). `UpdateSettingsRequest` carries optional section fields (`optional SyncSettings sync = 1;`, and future sections as additional optional fields) so callers only send the section(s) they are changing. The storage layer merges only the provided top-level section(s) atomically in Postgres (`INSERT ... ON CONFLICT (user_id) DO UPDATE SET settings = user_settings.settings || EXCLUDED.settings, updated_at = now()`) rather than overwriting the full JSONB document, preventing cross-section clobbering and lost updates as new settings pages are added. `sync.v1.SyncService` stays focused on sync history (`ListSyncLogs`).
  - Sync frequency (`sync_interval_seconds`, `0` = disabled; positive values >= 60s) defaults to `0` when no row exists yet, keeping local dev quiet automatically without environment variables or compose changes.
  - On startup, `budget-server` loads the interval from `user_settings` (for `user_id = ""`). Updating via `SettingsService.UpdateSettings` persists to `user_settings` and notifies `scheduler.SetInterval(...)` so the new cadence takes effect immediately without restarting the container.
- **Unified push + pull `sync_logs` table:** Records every sync attempt across both directions:
  - `id` (UUID), `started_at`, `finished_at`, `duration_ms`
  - `direction` (`pull` | `push`)
  - `provider` (`plaid` | `financekit`)
  - `trigger` (`scheduled` | `manual` | `push`)
  - `account_id` (nullable UUID — set for single-account Plaid syncs and FinanceKit pushes; null for all-accounts Plaid syncs)
  - `status` (`success` | `error` | `skipped`)
  - `inserted_count`, `updated_count`, `deleted_count` (counts only — no financial details, merchant names, or amounts)
  - `error_message` (nullable sanitized error summary)
- **FinanceKit push logging is additive and non-breaking:** `FinanceKitService.PushChanges` keeps its exact existing contract and transaction atomicity; recording a `sync_logs` row happens alongside/after the push result without altering FinanceKit sync behavior.
- **UI navigation:** Add a **Sync** entry (e.g. under the Account menu alongside **API keys**, or in the sidebar) routing to `/sync`, displaying:
  1. **Automatic sync frequency** control (Disabled, 15m, 1h, 6h, 12h, 24h, or custom duration >= 1m) with save feedback.
  2. **Sync log** table (newest first, cursor-paginated, filterable by direction `All` / `Pull` / `Push` and provider) showing time, direction badge (`Pull` / `Push`), provider (`Plaid` / `FinanceKit`), trigger (`Scheduled` / `Manual` / `iOS Push`), account, status badge, transaction counts, duration, and expandable/visible error message on failures.

## Tasks

### P3-S1 DB migrations & Bob storage layer for `user_settings` and `sync_logs`

- Add up/down migrations in `scripts/db_migrations/migrations/` creating `user_settings` (`user_id TEXT PRIMARY KEY DEFAULT ''`, `settings JSONB NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(settings) = 'object')`, `updated_at TIMESTAMPTZ NOT NULL DEFAULT now()`) and `sync_logs` (additive only; does not touch existing tables/rows).
- Run `make migrate` and `make generate` to update Bob models.
- Add storage packages:
  - `internal/storage/settings/`: unexported persistence struct (with `schema_version`) encoded/decoded to/from the `settings` JSONB column (never leaked outside the storage package), mapped to/from a public Go domain model (`UserSettings` / `SyncSettings`), with `Get(ctx, userID)` (defaulting to disabled sync interval `0` when no row exists for `user_id = ""`) and section-partial `Update(ctx, userID, patch)` performing an atomic JSONB top-level merge upsert (`INSERT ... ON CONFLICT (user_id) DO UPDATE SET settings = user_settings.settings || EXCLUDED.settings, updated_at = now()`) so omitted sections are preserved.
  - `internal/storage/synclog/`: insert a sync log entry and cursor-paginated list with optional direction/provider filters.
- Add unit tests for both storage packages (including JSONB round-trip, missing-row defaults, and verifying a partial update preserves unrelated keys already stored in `settings`).

Acceptance: `make format`, `go test ./...`, and migrations apply/rollback cleanly on Postgres.

### P3-S2 Protobuf `settings.v1.SettingsService` & `sync.v1.SyncService`

- Add `proto/settings/v1/settings.proto` defining `settings.v1.SettingsService`:
  - `GetSettings` returning a `UserSettings` message (containing a nested `SyncSettings` message with `interval_seconds`, plus `updated_at` on the response).
  - `UpdateSettings` accepting optional section fields (e.g., `optional SyncSettings sync = 1;`) so callers only send the section(s) being updated, returning the updated `UserSettings` and `updated_at`.
- Add `proto/sync/v1/sync.proto` defining `sync.v1.SyncService`:
  - `ListSyncLogs` (cursor pagination, optional direction/provider filters, returning `SyncLogEntry` list).
- Run `make proto-generate` in `budget-server`.

Acceptance: `make proto-generate` and `go test ./...` pass.

### P3-S3 Background `Scheduler` with live `SetInterval` and graceful shutdown

- Add `internal/sync/scheduler.go`:
  - Define a narrow `Syncer` interface (`Sync(ctx context.Context, accountIDs []uuid.UUID) error`) satisfied by `*Orchestrator`.
  - `Scheduler` struct with `syncer Syncer`, initial `interval time.Duration`, fixed per-run `timeout` (default `5 * time.Minute`), `logger *logrus.Logger`, and an injectable ticker/trigger factory for deterministic tests.
  - `SetInterval(d time.Duration)` safe for concurrent calls: updates the active cadence immediately (disabled -> active, active -> new interval, active -> disabled) without restarting the server.
  - `Run(ctx context.Context)`:
    - Stays alive until `ctx` is cancelled (even when interval is `0`, so a later `SetInterval(>0)` activates it immediately).
    - On each tick, derive `runCtx, cancel := context.WithTimeout(ctx, s.timeout)`, call `s.syncer.Sync(runCtx, nil)`, and log start, duration, and outcome:
      - `errors.Is(err, ErrSyncInProgress)` → log at `Info` (`"scheduled sync skipped: sync already in progress"`), do not treat as an error.
      - `ctx.Err() != nil` during shutdown → log at `Info` and exit cleanly.
      - Any other error → log at `Error` and continue waiting for the next tick (never panic or stop the loop).
- Add `internal/sync/scheduler_test.go` covering:
  - Disabled when `interval <= 0` (never calls `Sync`).
  - Fires on each tick and passes `nil` `accountIDs`.
  - `ErrSyncInProgress` is skipped without stopping future ticks.
  - Provider error is logged without stopping future ticks.
  - Live `SetInterval` transitions (disabled -> active, active -> new interval, active -> disabled).
  - Cancelling `ctx` stops the loop cleanly and returns.
- Graceful shutdown:
  - In `api/connect.go`: update `ConnectServer.Serve(ctx context.Context)` to shut down `http.Server` gracefully via `server.Shutdown(shutdownCtx)` when `ctx` is cancelled (e.g. 15s drain timeout), ignoring `http.ErrServerClosed`.
  - In `main.go`: create root context with `signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)`, load the initial interval from `user_settings` (for `user_id = ""`, defaulting to `0`), run `scheduler.Run(ctx)` in a tracked goroutine (`sync.WaitGroup`), pass `ctx` to `connectSrv.Serve(ctx)`, and wait for both to finish before calling `op.Stop()`.
  - Add a test in `api/connect_test.go` verifying `Serve(ctx)` stops cleanly when `ctx` is cancelled.

Acceptance: `make format` and `go test -race ./...` pass; `budget-server` starts cleanly in `budget-stack` (`make start-local`) and exits cleanly on `docker compose stop`.

### P3-S4 Record sync log entries for Plaid pull syncs and FinanceKit push syncs

- Record `sync_logs` rows for:
  - Scheduled Plaid pull syncs (`direction=pull`, `provider=plaid`, `trigger=scheduled`) including skipped (`ErrSyncInProgress`) and failed runs.
  - Manual Plaid pull syncs from `AccountService.SyncAccounts` (`direction=pull`, `provider=plaid`, `trigger=manual`).
  - FinanceKit push syncs from `FinanceKitService.PushChanges` (`direction=push`, `provider=financekit`, `trigger=push`) with `inserted`/`updated`/`deleted` counts and `account_id`.
- Ensure no merchant names, descriptions, or amounts are written to `sync_logs`.
- Add unit tests covering all three paths.

Acceptance: `make format` and `go test -race ./...` pass.

### P3-S5 Connect handlers for `SettingsService` & `SyncService` and wiring

- Implement `internal/connecthandlers/v1/settings/` (`GetSettings`, `UpdateSettings`):
  - Validate any provided section (when `sync` is present, enforce `sync.interval_seconds == 0 || sync.interval_seconds >= 60`).
  - `UpdateSettings` merges only the provided section(s) into `user_settings` (for `user_id = ""`) and, when `sync` was updated, calls `scheduler.SetInterval(...)` so the new schedule takes effect immediately.
- Implement `internal/connecthandlers/v1/sync/` (`ListSyncLogs`).
- Register `SettingsService` and `SyncService` in `api/connect.go` (web-accessible, same auth posture as `AccountService`) and wire in `main.go`.
- Add handler tests and update `api/connect_test.go`.

Acceptance: `make format` and `go test -race ./...` pass; verified in `budget-stack`.

### P3-W1 Regenerate web Connect clients & add `src/queries/settings.ts` and `src/queries/sync.ts`

- Regenerate Connect TypeScript clients in `budget/src/connectRPC/gen/settings/v1/` and `budget/src/connectRPC/gen/sync/v1/` from the released `budget-server` proto.
- Add `settingsClient` and `syncClient` in `src/connectRPC/`.
- Add `settingsQueries` / `settingsMutations` in `src/queries/settings.ts` and `syncQueries` in `src/queries/sync.ts` with unit tests.

Acceptance: `pnpm lint`, `pnpm test`, and `pnpm build` pass.

### P3-W2 Sync settings & Sync log page in web UI

- Add `/sync` route (`src/components/Sync/SyncView.tsx`) and navigation link.
- Implement sync frequency selector wired to `settingsQueries.get` and `settingsMutations.update`.
- Implement sync log table wired to `syncQueries.logs` showing all push and pull logs with direction filter (`All` / `Pull` / `Push`), status badges, counts, duration, and pagination.
- Add unit tests for pure formatting helpers and `SyncView`.

Acceptance: `pnpm lint`, `pnpm test`, and `pnpm build` pass; verified visually in `budget-stack` (`make start-local`).

## Exit check

- Changing the sync frequency in the web UI persists in `user_settings` across page refreshes and `budget-server` restarts, and immediately updates the active schedule without restarting the container or setting env vars.
- Scheduled Plaid runs advance `Last synced` automatically, skip cleanly if a manual sync is already running, and leave FinanceKit accounts untouched.
- Triggering a manual Plaid sync, waiting for a scheduled Plaid sync, and receiving a FinanceKit push from iOS all appear in the UI **Sync log** with accurate direction (`Pull` / `Push`), provider, trigger, status, counts, and duration.
- Filtering the sync log by Pull vs. Push works as expected.
- Restarting the `budget-server` container logs a clean shutdown without aborting an in-flight sync.
