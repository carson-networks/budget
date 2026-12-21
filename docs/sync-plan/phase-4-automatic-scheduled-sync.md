# Phase 4: automatic scheduled sync

[Overview](README.md) · [Working rules](working-rules.md) · Previous: [Phase 3](phase-3-settings-foundation.md)

Read the working rules before starting any task here.

**Depends on:** Phase 1 (`budget-server` single-flight lock, error isolation, and `last_synced_at` updates) and Phase 3 released (`settings.v1` proto, `sync` settings, and the notifier). Independent of Phase 2.

**Outcome:** `budget-server` automatically syncs pull-based accounts (Plaid) on the interval and time limit chosen on a new web **Settings** page, reads every scheduler input from the persisted `sync` settings (no environment variables), picks up changes without a restart, skips ticks cleanly if a manual sync is already running, shuts down gracefully on `SIGINT`/`SIGTERM`, and leaves FinanceKit accounts untouched.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [x] | P4-S1 | Settings-driven `Scheduler` in `internal/sync` | budget-server | Agent |
| [x] | P4-S2 | Wire `Scheduler` and graceful shutdown in `main.go` and `api/connect.go` | budget-server | Agent |
| [x] | P4-W1 | Regenerate the web client and add `settingsQueries` / `settingsMutations` | budget | Agent |
| [-] | P4-W2 | Settings page with an **Automatic sync** section *(superseded by [Phase 5](phase-5-per-provider-sync.md), rolled into P5-W2)* | budget | Agent |
| [-] | P4-H1 | Deploy, then turn on automatic sync (every 6 hours) from the production Settings page *(superseded by P5-H1)* | infra-prod | Human |
| [-] | — | Exit check passed *(superseded by Phase 5 exit check)* | — | Human |

Server (`P4-S*`) and web (`P4-W*`) tasks can run in parallel: the web tasks only need the Phase 3 proto.

## Tasks

### P4-S1 Settings-driven `Scheduler` in `internal/sync`

The scheduler reads `enabled`, `interval_minutes`, and `timeout_minutes` only from the persisted `sync` settings. Do not add `SYNC_*` environment variables or fields to `internal/config`.

- Add `internal/sync/scheduler.go`:
  - A narrow `Syncer` interface (`Sync(ctx context.Context, accountIDs []uuid.UUID) error`) satisfied by `*Orchestrator`.
  - `Scheduler` with `syncer Syncer`, `loadSettings func(ctx) (settingsstore.SyncSettings, error)` (wired to `reader.InstanceSettings.GetSync(ctx)`), `changes <-chan struct{}` (from `Notifier.SubscribeSync()`), `logger *logrus.Logger`, and an injectable timer factory for deterministic tests.
  - `Run(ctx context.Context)` loops:
    1. Load `SyncSettings`. If loading fails, log at `Error` and retry after 1 minute (or on a change, or on shutdown).
    2. If `Enabled` is false, log once per change that automatic sync is disabled, then wait for a change or `ctx.Done()`.
    3. Otherwise start a timer for `Interval()` and wait for the timer, a change, or `ctx.Done()`. A change goes back to step 1 and restarts the timer from now.
    4. When the timer fires, derive `runCtx, cancel := context.WithTimeout(ctx, current.Timeout())` from the settings loaded in step 1, call `s.syncer.Sync(runCtx, nil)`, and log start, duration, and outcome:
       - `errors.Is(err, ErrSyncInProgress)` → `Info` (`"scheduled sync skipped: sync already in progress"`), not an error.
       - `ctx.Err() != nil` during shutdown → `Info` and return.
       - Any other error → `Error`, then continue the loop (never panic or stop).
  - The scheduler does not run on startup; the first sync happens one interval after start or after the last settings change. (Running when overdue after a restart is out of scope for this plan.)
- Add `internal/sync/scheduler_test.go`:
  - Disabled settings never call `Sync`; enabling via a change starts ticking.
  - Each tick calls `Sync` with `nil` `accountIDs` and a context whose deadline comes from `timeout_minutes`; a changed timeout applies from the next run.
  - Changing the interval while waiting restarts the timer with the new interval.
  - Disabling while waiting stops further ticks.
  - `ErrSyncInProgress` and provider errors are logged without stopping future ticks.
  - A settings-load error retries and recovers.
  - Cancelling `ctx` stops the loop cleanly.

Acceptance: `make format` and `go test -race ./internal/sync/...` pass.

### P4-S2 Wire `Scheduler` and graceful shutdown in `main.go` and `api/connect.go`

- In `api/connect.go`:
  - Change `Serve()` to `Serve(ctx context.Context)`. It shuts the `http.Server` down gracefully with `server.Shutdown(shutdownCtx)` (15 s drain timeout) when `ctx` is cancelled, and ignores `http.ErrServerClosed`.
- In `main.go`:
  - Create the root context with `signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)`.
  - Pass the `settings.Notifier` created in Phase 3 to the scheduler too (`SubscribeSync()`), and wire `loadSettings` to `storage.Read().InstanceSettings.GetSync(ctx)`, so saves through `SettingsService` reach it.
  - Always start `scheduler.Run(ctx)` in a goroutine tracked by a `sync.WaitGroup`. Whether it syncs is decided by the stored settings.
  - Pass `ctx` to `connectSrv.Serve(ctx)`.
  - On shutdown, wait for both the HTTP server and the scheduler goroutine before `op.Stop()` and exiting.
- Add a test in `api/connect_test.go` verifying `Serve(ctx)` stops cleanly when `ctx` is cancelled.

Acceptance: `make format` and `go test -race ./...` pass; in `budget-stack` (`make start-local`), saving `{enabled: true, interval_minutes: 60}` through `UpdateInstanceSettings` logs a scheduled sync about 60 minutes later without a restart, saving `enabled: false` stops further ticks, and `docker compose stop` logs a clean shutdown.

### P4-W1 Regenerate the web client and add `settingsQueries` / `settingsMutations`

- In `buf.gen.yaml`, bump the `budget-server` `tag` to the Phase 3 release (or later) and regenerate (`src/connectRPC/gen/settings/v1/` appears). Do not regenerate unrelated packages by hand.
- In `src/connectRPC/connect.ts`, add `settingsClient` for `SettingsService`, and export any types the UI needs from `src/connectRPC/types.ts`, as other clients do.
- Add `src/queries/settings.ts`:
  - `settingsQueries.all()` key root, and `settingsQueries.instance()` using `queryOptions` that calls `rpc(settingsClient.getInstanceSettings({}))` and returns `settings`.
  - `settingsMutations.updateSync` using `mutationOptions` with `mutationKey: ["settings", "instance", "sync"]`, `mutationFn: (sync: SyncSettings) => rpc(settingsClient.updateInstanceSettings({ namespace: { case: "sync", value: sync } }))`, and `invalidatesOnSettled(settingsQueries.all())`.
- Add a pure form/validation helper `src/components/Settings/syncSettingsForm.ts` exporting `SyncSettingsFormValues` (`{ enabled: boolean; intervalMinutes: string; timeoutMinutes: string }`), `SyncSettingsFormErrors`, `MIN_SYNC_INTERVAL_MINUTES` (`60`), `MIN_SYNC_TIMEOUT_MINUTES` (`1`), `MAX_SYNC_TIMEOUT_MINUTES` (`60`), `fromSyncSettings`, `validateSyncSettingsForm`, `isSyncSettingsFormValid`, `isSyncSettingsFormDirty`, and `toSyncSettings`. Validation mirrors the server's `UpdateSyncSettings` rules whether `enabled` is true or false: `intervalMinutes` is a whole integer `>= 60`, `timeoutMinutes` is a whole integer between `1` and `60`, and `timeoutMinutes < intervalMinutes`.
- Tests in `src/queries/settings.test.tsx` and `src/components/Settings/syncSettingsForm.test.ts`: query returns mapped settings; mutation sends the `sync` `oneof` case and invalidates `settingsQueries.all()`; form helpers cover round-trip conversion, dirty detection, valid boundaries, and every validation failure.

Acceptance: `pnpm lint`, `pnpm test`, and `pnpm build` pass.

### P4-W2 Settings page with an **Automatic sync** section

- Add `src/components/Settings/SettingsView.tsx`, using `ViewShell` like `ApiKeysView`, with title **Settings**.
- Add an **Automatic sync** section (`src/components/Settings/SyncSettingsSection.tsx`):
  - Description: "Sync bank accounts connected through Plaid on a schedule. Apple Wallet accounts sync from the iPhone app."
  - A `Switch` labelled **Sync automatically** bound to `enabled`.
  - Two numeric text inputs (`NumberInput` with `hideControls`, `allowDecimal={false}`, `allowNegative={false}`) where the user types a number of minutes: **How often (minutes)** bound to `intervalMinutes` and **Stop a sync after (minutes)** bound to `timeoutMinutes`. Both stay editable while the switch is off so choices are kept.
  - A **Save** button submits the full `SyncSettings` value via `settingsMutations.updateSync`, validating with `validateSyncSettingsForm` on submit (showing field-level errors without calling the RPC when invalid), showing a loading state while pending, and showing a dismissible error `Alert` (`title="Could not save sync settings"`) on RPC failure.
  - Loading and error states for `settingsQueries.instance()` follow `ApiKeysView`.
- In `src/App.tsx`, add the `settings` route. In `src/components/AppShell/AccountMenu.tsx`, add a **Settings** item (`IconSettings`) above **API keys** that navigates to `/settings`.
- Tests (`SettingsView.test.tsx`, `SyncSettingsSection.test.tsx`, and `AccountMenu.test.tsx`): renders stored values; toggling the switch and typing valid minutes then saving sends the full `SyncSettings` value; invalid minute inputs show field validation errors without calling the RPC; a rejected save shows the error alert; the menu item navigates to `/settings`.

Acceptance: `pnpm lint`, `pnpm test`, and `pnpm build` pass; verified in `budget-stack` (`make start-local`) that a change on the Settings page survives a page reload and a `budget-server` restart.

### P4-H1 Deploy and turn on automatic sync in production

Human task:
- Deploy the `budget-server` release, then the web release.
- On the production **Settings** page, turn on **Sync automatically**, enter **360** minutes (every 6 hours) and save.
- Raise **Stop a sync after** on the same page if the 5-minute default is too short for initial Plaid syncs.

## Exit check

- Changing the interval or time limit, or turning automatic sync off, on the Settings page takes effect without restarting `budget-server`, and the choice survives a restart.
- `budget-server` has no `SYNC_*` environment variables; the scheduler's behavior comes only from the stored `sync` settings.
- Production `budget-server` logs show scheduled sync runs at the chosen interval, with duration and no financial details.
- Plaid accounts' `Last synced` timestamps advance automatically in the web UI without clicking **Sync**.
- Clicking **Sync** in the web UI during a scheduled tick returns `sync already in progress` cleanly (and vice versa: a scheduled tick during a manual sync logs skipped).
- FinanceKit accounts are untouched by scheduled runs.
- Restarting the `budget-server` container logs a clean shutdown without aborting an in-flight sync.
