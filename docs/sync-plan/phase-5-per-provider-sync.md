# Phase 5: per-provider sync schedules

[Overview](README.md) · [Working rules](working-rules.md) · Previous: [Phase 4](phase-4-automatic-scheduled-sync.md)

Read the working rules before starting any task here.

**Depends on:** Phase 4 merged in `budget-server` (`internal/scheduler`, `internal/sync/scheduler.go`, graceful shutdown) and `P4-W1` merged in `budget` (`settingsClient`, `models/settings`, `queries/settings`, `syncSettingsForm.ts`). `P4-W2`, `P4-H1`, and the Phase 4 exit check are superseded by Phase 5.

**Outcome:** Each pull-based sync provider has its own independent automatic sync settings (`enabled`, `interval_minutes`, `timeout_minutes`) inside its own subsection under **Settings → Automatic sync** (starting with **Plaid**; extensible to future pull providers later). FinanceKit remains push-based from iOS and excluded. There is no global sync section, no DB migrations or data migrations (since sync work is not deployed to production yet), and breaking proto/settings shape changes are explicitly approved.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [ ] | P5-S1 | Per-provider `SyncSettings` storage model (JSONB, no DB migration) and `UpdateSyncSettings` action | budget-server | Agent |
| [ ] | P5-S2 | Update `settings.v1.SettingsService` proto and handlers for per-provider sync settings | budget-server | Agent |
| [ ] | P5-S3 | Per-provider locking in `Orchestrator`, provider-scoped sync, and multi-provider `Scheduler` manager | budget-server | Agent |
| [ ] | P5-W1 | Regenerate web client and update `models/settings`, `queries/settings`, and `syncSettingsForm` | budget | Agent |
| [ ] | P5-W2 | Settings page with per-provider **Automatic sync** subsections (rolls in P4-W2 route and menu) | budget | Agent |
| [ ] | P5-H1 | Deploy server then web release and enable Plaid automatic sync in production | infra-prod | Human |
| [ ] | — | Exit check passed | — | Human |

Server (`P5-S*`) tasks run first in order; web (`P5-W*`) tasks wait on the Phase 5 `budget-server` release tag containing the updated `settings.v1` proto.

## Tasks

### P5-S1 Per-provider `SyncSettings` storage model and `UpdateSyncSettings` action

No DB migration and no data migration. Repurpose the `"sync"` JSONB document in existing `instance_settings` directly.

- In `internal/storage/settings/model.go`:
  - Replace the flat global fields on `SyncSettings` with:
    - `ProviderSyncSettings{Enabled bool; IntervalMinutes int; TimeoutMinutes int}` (JSON tags `enabled`, `interval_minutes`, `timeout_minutes`), `DefaultProviderSyncSettings()` returning `{Enabled: false, IntervalMinutes: 360, TimeoutMinutes: 5}`, and `Interval() time.Duration` / `Timeout() time.Duration`.
    - `SyncSettings{Plaid ProviderSyncSettings}` (JSON tag `plaid`), with `DefaultSyncSettings()` returning Plaid set to `DefaultProviderSyncSettings()`.
- In `internal/storage/settings/reader.go`:
  - Ensure `GetSync` decodes each provider entry over `DefaultProviderSyncSettings()` (no legacy flat fields).
- In `internal/operator/actions/update_sync_settings.go`:
  - Reuse `UpdateSyncSettings` directly with `Settings settingsstore.SyncSettings` and `Notifier *settings.Notifier`.
  - Validate each provider before writing (starting with `a.Settings.Plaid`): `IntervalMinutes >= 60` (even when disabled), `1 <= TimeoutMinutes <= 60`, and `TimeoutMinutes < IntervalMinutes` (all wrapping `ErrInvalidSyncSettings`).
  - Inside `Perform(ctx, writer)`: save wholesale via `writer.InstanceSettings.UpdateSync(ctx, a.Settings)` (no `GetSync` read-modify-write). `AfterCommit()` still calls `a.Notifier.NotifySync()`.
- Update unit tests in `internal/storage/settings/reader_test.go` and `internal/operator/actions/update_sync_settings_test.go`, covering defaults and partial provider decoding, boundary validation per provider, and wholesale `SyncSettings` persistence (no `SyncProvider` enum, no legacy flat fields).

Acceptance: `make format` and `go test -race ./internal/storage/... ./internal/operator/...` pass; zero SQL migration files added or edited.

### P5-S2 Update `settings.v1.SettingsService` proto and handlers

This plan explicitly approves the breaking `.proto` change (not yet in production); no separate sign-off is needed.

- Update `proto/settings/v1/settings.proto`:
  - Replace the flat `SyncSettings` fields with:

    ```proto
    message ProviderSyncSettings {
      bool enabled = 1;
      int32 interval_minutes = 2;
      int32 timeout_minutes = 3;
    }

    message SyncSettings {
      ProviderSyncSettings plaid = 1;
    }

    message UpdateInstanceSettingsRequest {
      oneof namespace {
        SyncSettings sync = 1;
      }
    }
    ```

  - Regenerate Go code (`buf generate`) and commit it.
- Update `internal/connecthandlers/v1/settings/`:
  - `GetInstanceSettings` returns `SyncSettings.plaid` populated from `reader.InstanceSettings.GetSync(ctx)`.
  - `UpdateInstanceSettings` maps `SyncSettings` directly (`CodeInvalidArgument` on missing `sync.plaid`), runs `actions.UpdateSyncSettings`, logs `namespace`, timing, and outcome only (no financial data), and reloads `InstanceSettings`.
- Update handler tests in `internal/connecthandlers/v1/settings/` and `api/connect_test.go`.

Acceptance: `make format` and `go test -race ./...` pass; in `budget-stack` (`make start-local`), `GetInstanceSettings` returns `sync.plaid` with defaults and `UpdateInstanceSettings` persists Plaid schedule changes across restarts.

### P5-S3 Per-provider locking in `Orchestrator` and multi-provider `Scheduler` manager

- Per-provider locking and provider-scoped sync in `internal/sync/orchestrator.go`:
  - Replace the single global `running atomic.Bool` with a mutex-protected `inFlight map[syncstore.SyncType]struct{}` so two different pull providers can sync concurrently while overlapping syncs for the same provider return `ErrSyncInProgress`.
  - Add `SyncProvider(ctx context.Context, syncType syncstore.SyncType) error` on `IOrchestrator` / `Orchestrator` (regenerated in mocks) to sync a single pull provider under its per-provider lock.
  - Overlapping manual and scheduled syncs for the same provider return `ErrSyncInProgress` and release cleanly on defer. FinanceKit remains push-only and a no-op.
- Multi-provider scheduler manager in `internal/sync/scheduler.go` (reusing `internal/scheduler`):
  - Replace single-job `NewScheduler` with a manager that keeps the blocking `Run(ctx context.Context)` contract for `main.go` and manages one child `*scheduler.Scheduler` goroutine per pull provider (currently `sync:plaid`).
  - Reconciles on startup and on every `changes` wakeup from `Notifier.SubscribeSync()` (retrying after 1 minute if loading settings fails).
  - Spawns a child `*scheduler.Scheduler` (using `internal/scheduler.New` with `Name: "sync:" + provider`) calling `syncer.SyncProvider(ctx, syncType)` (wrapping `ErrSyncInProgress` with `scheduler.ErrSkipped`).
  - Tracks each running child's last-seen `ProviderSyncSettings`; only signals a provider's child when that provider's settings actually changed so updating a future provider never resets Plaid's timer.
  - On parent `ctx` cancellation (`SIGINT`/`SIGTERM`), cancels all children and waits for all in-flight syncs before returning.
  - Check `main.go` wiring matches the manager constructor and callbacks.
- Tests (`testing/synctest`, `t.Parallel()`, `t.Context()`, `wg.Go`, mockery mocks per repo conventions):
  - `internal/sync/orchestrator_test.go`: concurrent sync of two different pull providers both succeed; overlapping sync for the same provider returns `ErrSyncInProgress`; FinanceKit remains untouched.
  - `internal/sync/scheduler_test.go`: per-provider independent intervals; updating one provider does not reset another provider's timer; disabling one provider stops only that provider; `ErrSyncInProgress` skips without stopping future ticks; cancelling parent `ctx` drains all active child schedulers cleanly.

Acceptance: `make format` and `go test -race ./...` pass; verified in `budget-stack` (`make start-local`) that Plaid schedule changes reload without restart and `docker compose stop` logs a clean shutdown.

### P5-W1 Regenerate web client and update settings models, queries, and form helpers

- Wait on the Phase 5 `budget-server` release tag (containing the updated `settings.v1` proto).
- Bump `buf.gen.yaml` tag to that release and run `pnpm generate` (only `settings/v1` regenerated).
- Update `src/connectRPC/types.ts` to re-export `ProviderSyncSettings` and its schema alongside `SyncSettings`.
- Update `src/models/settings.ts` (+ `settings_test.ts`, `src/models/index.ts`):
  - `ProviderSyncSettings` (`enabled`, `intervalMinutes`, `timeoutMinutes`), `SyncSettings` (`{ plaid: ProviderSyncSettings }`), `InstanceSettings` (`{ sync: SyncSettings }`), and mapper helpers.
- Update `src/queries/settings.ts` (+ `settings.test.tsx`):
  - `settingsQueries.instance()` returns mapped `InstanceSettings` with `sync.plaid`.
  - `settingsMutations.updateSync` accepts wholesale `SyncSettings` (`{ plaid: ProviderSyncSettings }`) and sends `{ namespace: { case: "sync", value: { plaid: input.plaid } } }`, invalidating `settingsQueries.all()`.
- Update `src/components/Settings/syncSettingsForm.ts` (+ `syncSettingsForm.test.ts`):
  - Keep existing validation rules (`MIN_SYNC_INTERVAL_MINUTES = 60`, `MIN_SYNC_TIMEOUT_MINUTES = 1`, `MAX_SYNC_TIMEOUT_MINUTES = 60`, `timeout < interval`, enforced whether enabled or disabled) adapted for `ProviderSyncSettings`.

Acceptance: `pnpm lint` (on `src`), `pnpm test`, and `pnpm build` pass.

### P5-W2 Add Settings page with per-provider **Automatic sync** subsections

Rolls in the **Settings** route (`/settings`) and **AccountMenu** item from superseded `P4-W2`.

- Add `src/components/Settings/SettingsView.tsx`, `src/components/Settings/SyncSettingsSection.tsx`, and `src/components/Settings/ProviderSyncCard.tsx`:
  - `SettingsView` uses `ViewShell` with title **Settings**, `settingsQueries.instance()`, `LoadingState` / `ErrorAlert` early returns matching `ApiKeysView`, and `DEFAULT_PROVIDER_SYNC_SETTINGS` fallback.
  - Inside the **Automatic sync** `SectionCard`, include the description ("Sync bank accounts on a schedule. Apple Wallet accounts sync from the iPhone app.") with no global sync fields.
  - Render one `ProviderSyncCard` per pull sync provider (currently **Plaid**), remounted via `key` scoped to that provider's saved fields (no `useEffect`), with:
    - Provider heading (e.g. **Plaid**).
    - **Sync automatically** `Switch`.
    - **How often (minutes)** `NumberInput` (`hideControls`, `allowDecimal={false}`, `allowNegative={false}`, `clampBehavior="none"`).
    - **Sync timeout (minutes)** `NumberInput` (`hideControls`, `allowDecimal={false}`, `allowNegative={false}`, `clampBehavior="none"`).
    - Dismissible error `Alert` (`title="Could not save sync settings"`) scoped to that provider's save failure.
    - **Save** button (`loading={mutation.isPending}`) submitting wholesale `SyncSettings` with the edited provider merged in (`{ ...sync, plaid: nextPlaid }`) via `settingsMutations.updateSync`.
- In `src/App.tsx`, add the `settings` route. In `src/components/AppShell/AccountMenu.tsx`, add a **Settings** item (`IconSettings`) above **API keys** that navigates to `/settings`.
- Tests (`SettingsView.test.tsx`, `SyncSettingsSection.test.tsx`, `ProviderSyncCard.test.tsx`, and `AccountMenu.test.tsx`):
  - Renders a subsection for Plaid with stored values and no global sync fields.
  - Saving a provider sends wholesale `SyncSettings` (`{ ...sync, plaid: nextPlaid }`).
  - Invalid minute inputs show field validation errors without calling the RPC; rejected save shows the dismissible error alert.
  - Account menu **Settings** item navigates to `/settings`.

Acceptance: `pnpm lint` (on `src`), `pnpm test`, and `pnpm build` pass; verified in `budget-stack` (`make start-local`) that Plaid settings survive both a page reload and a `budget-server` restart.

### P5-H1 Deploy and enable Plaid automatic sync in production

Human task:
- Deploy the `budget-server` release, then the web release.
- On production **Settings → Automatic sync**, enable **Plaid** and set the desired interval (in minutes) and sync timeout.

## Exit check

- Plaid appears in its own subsection under **Settings → Automatic sync** (no global sync fields).
- Changing Plaid's schedule takes effect without restarting `budget-server` and survives a restart.
- Overlapping manual and scheduled Plaid sync returns `sync already in progress` cleanly.
- FinanceKit remains untouched and does not appear under automatic sync.
- Restarting `budget-server` logs a clean shutdown without aborting an in-flight sync.
