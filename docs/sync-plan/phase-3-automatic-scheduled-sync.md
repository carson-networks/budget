# Phase 3: automatic scheduled sync

[Overview](README.md) · [Working rules](working-rules.md) · Previous: [Phase 2](phase-2-web-ui-sync-button.md) · Next: [Phase 4](phase-4-hardening.md)

Read the working rules before starting any task here.

**Depends on:** Phase 1 (`budget-server` single-flight lock, error isolation, and `last_synced_at` updates). Independent of Phase 2.

**Outcome:** `budget-server` automatically syncs pull-based accounts (Plaid) on a configurable time interval (`SYNC_INTERVAL`), skips ticks cleanly if a manual sync is already running, shuts down gracefully on `SIGINT`/`SIGTERM`, and leaves FinanceKit accounts untouched.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [ ] | P3-S1 | Sync schedule configuration in `internal/config` | budget-server | Agent |
| [ ] | P3-S2 | Background `Scheduler` in `internal/sync` with unit tests | budget-server | Agent |
| [ ] | P3-S3 | Wire `Scheduler` and graceful shutdown in `main.go` and `api/connect.go` | budget-server | Agent |
| [ ] | P3-X1 | Add `SYNC_INTERVAL` defaults to `budget-stack/compose.yaml` | budget-stack | Agent |
| [ ] | P3-H1 | Set production `SYNC_INTERVAL` in `infra-prod` and deploy | infra-prod | Human |
| [ ] | — | Exit check passed | — | Human |

## Tasks

### P3-S1 Sync schedule configuration in `internal/config`

- In `internal/config/config.go`:
  - Add fields to `Config`:
    - `SyncInterval time.Duration` — parsed from `SYNC_INTERVAL` via `time.ParseDuration` (default `0`, meaning disabled). Reject negative durations; reject positive durations below a safe floor (e.g. `1m`) so a typo like `5s` cannot hammer Plaid.
    - `SyncOnStart bool` — parsed from `SYNC_ON_START` via `strconv.ParseBool` (default `false`).
    - `SyncTimeout time.Duration` — parsed from `SYNC_TIMEOUT` via `time.ParseDuration` (default `5 * time.Minute`). Reject non-positive durations.
- Add unit tests in `internal/config/config_test.go` covering defaults, valid durations/booleans, `0` (disabled), negative/too-small `SYNC_INTERVAL`, and invalid env values.

Acceptance: `make format` and `go test ./internal/config/...` pass.

### P3-S2 Background `Scheduler` in `internal/sync` with unit tests

- Add `internal/sync/scheduler.go`:
  - Define a narrow `Syncer` interface (`Sync(ctx context.Context, accountIDs []uuid.UUID) error`) satisfied by `*Orchestrator`.
  - `Scheduler` struct with `syncer Syncer`, `interval time.Duration`, `timeout time.Duration`, `runOnStart bool`, `logger *logrus.Logger`, and an injectable ticker/trigger factory for deterministic tests.
  - `Run(ctx context.Context)`:
    - If `interval <= 0`, log that automatic sync is disabled and return immediately.
    - If `runOnStart` is true, run one sync pass before entering the ticker loop.
    - On each tick, derive `runCtx, cancel := context.WithTimeout(ctx, s.timeout)`, call `s.syncer.Sync(runCtx, nil)`, and log start, duration, and outcome:
      - `errors.Is(err, ErrSyncInProgress)` → log at `Info` (`"scheduled sync skipped: sync already in progress"`), do not treat as an error.
      - `ctx.Err() != nil` during shutdown → log at `Info` and exit cleanly.
      - Any other error → log at `Error` and continue waiting for the next tick (never panic or stop the loop).
- Add `internal/sync/scheduler_test.go`:
  - Disabled when `interval <= 0` (never calls `Sync`).
  - Fires on each tick and passes `nil` `accountIDs`.
  - `runOnStart: true` triggers once immediately before the first tick.
  - `ErrSyncInProgress` is skipped without stopping future ticks.
  - Provider error is logged without stopping future ticks.
  - Cancelling `ctx` stops the loop cleanly and returns.

Acceptance: `make format` and `go test -race ./internal/sync/...` pass.

### P3-S3 Wire `Scheduler` and graceful shutdown in `main.go` and `api/connect.go`

- In `api/connect.go`:
  - Update `ConnectServer.Serve(ctx context.Context)` (or add `ServeContext(ctx context.Context)`) to shut down the `http.Server` gracefully via `server.Shutdown(shutdownCtx)` when `ctx` is cancelled (e.g. 15s drain timeout), ignoring `http.ErrServerClosed`.
- In `main.go`:
  - Create root context with `signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)`.
  - Start `scheduler.Run(ctx)` in a tracked goroutine (`sync.WaitGroup`) when `envConfig.SyncInterval > 0`.
  - Pass `ctx` to `connectSrv.Serve(ctx)`.
  - On shutdown, wait for both the HTTP server and the scheduler goroutine to finish before calling `op.Stop()` and exiting.
- Add a test in `api/connect_test.go` verifying `Serve(ctx)` stops cleanly when `ctx` is cancelled.

Acceptance: `make format` and `go test -race ./...` pass; running `budget-server` in `budget-stack` (`make start-local`) with `SYNC_INTERVAL=1m` logs periodic scheduled syncs and exits cleanly on `docker compose stop`.

### P3-X1 Add `SYNC_INTERVAL` defaults to `budget-stack/compose.yaml`

- In `budget-stack/compose.yaml`, under `x-budget-server` `environment`:
  - Pass `SYNC_INTERVAL: ${SYNC_INTERVAL:-0}` and `SYNC_ON_START: ${SYNC_ON_START:-false}` so local development stays quiet by default while allowing one-line overrides in `.env` during testing.

Acceptance: `make start-local` in `budget-stack` starts cleanly with default `.env` (scheduler disabled) and runs scheduled ticks when `SYNC_INTERVAL=1m` is set.

### P3-H1 Set production `SYNC_INTERVAL` in `infra-prod` and deploy

Human task:
- Set `SYNC_INTERVAL` (recommended: `6h`) in production compose/env config in `infra-prod`.
- Deploy the new `budget-server` release.

## Exit check

- Production `budget-server` logs show scheduled sync runs occurring every `SYNC_INTERVAL` with duration and zero financial details.
- Plaid accounts' `Last synced` timestamps advance automatically in the web UI without clicking **Sync**.
- Clicking **Sync** in the web UI during a scheduled tick returns `sync already in progress` cleanly (and vice versa: a scheduled tick during a manual sync logs skipped).
- FinanceKit accounts are untouched by scheduled runs.
- Restarting the `budget-server` container logs a clean shutdown without aborting an in-flight sync.
