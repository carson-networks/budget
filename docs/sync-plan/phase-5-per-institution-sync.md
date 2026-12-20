# Phase 5: per-institution sync schedules

[Overview](README.md) · [Working rules](working-rules.md) · Previous: [Phase 4](phase-4-automatic-scheduled-sync.md)

Read the working rules before starting any task here.

**Depends on:** Phase 4 merged in `budget-server` (`internal/scheduler`, `internal/sync/scheduler.go`, graceful shutdown) and `budget` (`SettingsView`, `SyncSettingsSection`, `syncSettingsForm.ts`).

**Outcome:** Instead of a single global automatic sync schedule, each connected Plaid institution (`plaid_items` connection) has its own independent automatic sync settings (`enabled`, `interval_minutes`, `timeout_minutes`) configured inside its own subsection under **Settings → Automatic sync**. There are no global defaults or global sync fields, no DB migrations or data migrations (since sync settings are not deployed to production yet), and breaking proto/settings shape changes are explicitly approved. Two different institutions ticking simultaneously sync without blocking each other, while overlapping syncs for the same institution still return `ErrSyncInProgress`, and updating one institution's schedule does not reset another institution's timer.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [ ] | P5-S1 | Per-institution `SyncSettings` storage model (JSONB, no DB migration) and `UpdateSyncSettings` action | budget-server | Agent |
| [ ] | P5-S2 | Update `settings.v1.SettingsService` proto and handlers for per-institution sync settings | budget-server | Agent |
| [ ] | P5-S3 | Per-item locking in `Orchestrator`, item-scoped sync, and multi-institution `Scheduler` manager | budget-server | Agent |
| [ ] | P5-W1 | Regenerate web client and update `models/settings`, `queries/settings`, and `syncSettingsForm` | budget | Agent |
| [ ] | P5-W2 | Repurpose **Automatic sync** section with per-institution subsections and empty state | budget | Agent |
| [ ] | P5-H1 | Deploy server then web release and configure per-institution schedules in production | infra-prod | Human |
| [ ] | — | Exit check passed | — | Human |

Server (`P5-S*`) tasks run first in order; web (`P5-W*`) tasks wait on the Phase 5 `budget-server` release tag containing the updated `settings.v1` proto.

## Tasks

### P5-S1 Per-institution `SyncSettings` storage model and `UpdateSyncSettings` action

No DB migration and no data migration. Repurpose the `"sync"` JSONB document in existing `instance_settings` directly.

- In `internal/storage/settings/model.go`:
  - Replace the flat global fields on `SyncSettings` with:
    - `InstitutionSyncSettings{Enabled bool; IntervalMinutes int; TimeoutMinutes int}` (JSON tags `enabled`, `interval_minutes`, `timeout_minutes`), `DefaultInstitutionSyncSettings()` returning `{Enabled: false, IntervalMinutes: 360, TimeoutMinutes: 5}`, and `Interval() time.Duration` / `Timeout() time.Duration`.
    - `SyncSettings{Institutions map[uuid.UUID]InstitutionSyncSettings}` (JSON tag `institutions`, keyed by `plaid_items.id` UUID), `DefaultSyncSettings()` returning a non-nil empty map, and `(s SyncSettings) ForInstitution(id uuid.UUID) InstitutionSyncSettings` returning the saved entry or `DefaultInstitutionSyncSettings()`.
- In `internal/storage/settings/reader.go`:
  - Ensure `GetSync` always returns a non-nil `Institutions` map and decodes each entry over `DefaultInstitutionSyncSettings()`, ignoring any leftover legacy top-level keys from local dev databases without erroring.
- In `internal/operator/actions/update_sync_settings.go`:
  - Update `UpdateSyncSettings` to take `InstitutionID uuid.UUID`, `Enabled bool`, `IntervalMinutes int`, `TimeoutMinutes int`, and `Notifier *settings.Notifier`.
  - Validate before writing: `InstitutionID != uuid.Nil`, `IntervalMinutes >= 60` (even when disabled), `1 <= TimeoutMinutes <= 60`, and `TimeoutMinutes < IntervalMinutes` (all wrapping `ErrInvalidSyncSettings`).
  - Inside `Perform(ctx, writer)`: read current settings via `writer.InstanceSettings.GetSync(ctx)`, set `cfg.Institutions[a.InstitutionID] = ...`, and save via `writer.InstanceSettings.UpdateSync(ctx, cfg)`. `AfterCommit()` still calls `a.Notifier.NotifySync()`.
- Update unit tests in `internal/storage/settings/reader_test.go` and `internal/operator/actions/update_sync_settings_test.go`, including nil `InstitutionID`, preserving other institutions in the map on save, and ignoring legacy top-level JSON keys.

Acceptance: `make format` and `go test -race ./internal/storage/... ./internal/operator/...` pass; zero SQL migration files added or edited.

### P5-S2 Update `settings.v1.SettingsService` proto and handlers

This plan explicitly approves the breaking `.proto` change (not yet in production); no separate sign-off is needed.

- Update `proto/settings/v1/settings.proto`:
  - Replace the flat `SyncSettings` fields with:

    ```proto
    message InstitutionSyncSettings {
      string institution_id = 1;
      string institution_name = 2;
      repeated string account_names = 3;
      bool enabled = 4;
      int32 interval_minutes = 5;
      int32 timeout_minutes = 6;
    }

    message SyncSettings {
      repeated InstitutionSyncSettings institutions = 1;
    }

    message UpdateInstitutionSyncSettings {
      string institution_id = 1;
      bool enabled = 2;
      int32 interval_minutes = 3;
      int32 timeout_minutes = 4;
    }

    message UpdateInstanceSettingsRequest {
      oneof namespace {
        UpdateInstitutionSyncSettings sync = 1;
      }
    }
    ```

    `institution_id` is keyed by `plaid_items.id` UUID; `institution_name` and `account_names` are populated on reads so multiple connections at the same bank are clearly distinguishable.
  - Regenerate Go code (`buf generate`) and commit it.
- Update `internal/connecthandlers/v1/settings/`:
  - `loadInstanceSettings(ctx)` reads active Plaid items via `reader.Plaid.ListItemsWithLinks(ctx)` (and their linked account names) plus `reader.InstanceSettings.GetSync(ctx)`, building `SyncSettings.Institutions` in deterministic order (`created_at ASC` / item order) with `ForInstitution(item.ID)` defaults for unconfigured items. Orphaned/unlinked Plaid items are omitted. No separate `PlaidService.ListItems` RPC is needed.
  - `UpdateInstanceSettings` parses `institution_id` as a UUID (`CodeInvalidArgument` on empty/invalid UUID), verifies the institution exists among active Plaid items (`CodeNotFound` if unknown `plaid_items.id`), runs `actions.UpdateSyncSettings`, and reloads `InstanceSettings`. Log `institution_id` UUID, namespace, timing, and outcome only (no account names or financial data).
- Update handler tests in `internal/connecthandlers/v1/settings/` and `api/connect_test.go`.

Acceptance: `make format` and `go test -race ./...` pass; in `budget-stack` (`make start-local`), `GetInstanceSettings` lists linked Plaid institutions with defaults and `UpdateInstanceSettings` persists per-institution changes across restarts.

### P5-S3 Per-item locking in `Orchestrator` and multi-institution `Scheduler` manager

- Per-item locking and item-scoped sync in `internal/sync/orchestrator.go`:
  - Replace the single global `running atomic.Bool` with a mutex-protected per-item in-flight set (`inFlight map[uuid.UUID]struct{}`) and add `SyncPlaidItem(ctx context.Context, itemID uuid.UUID) error` (added to `IOrchestrator` / `Syncer` and regenerated in mocks):
    - Two different Plaid items syncing at the same time (e.g. two institutions both on a 60-minute interval starting together at boot) run concurrently without blocking or skipping each other.
    - Two overlapping syncs targeting the same Plaid item (e.g. manual UI click during that institution's scheduled tick, or two concurrent sync-all calls) return `ErrSyncInProgress`.
    - Syncing with empty `accountIDs` (manual **Sync all**) claims all active Plaid items atomically (returning `ErrSyncInProgress` if any active item is already syncing, releasing cleanly on defer; if 0 Plaid items exist, keeps FinanceKit no-op behavior).
    - `SyncPlaidItem(ctx, itemID)` resolves the item's linked account IDs via `reader.Plaid.ListAccountLinksByItemID(ctx, itemID)` (no-op if none) and syncs just that item under its per-item lock.
- Multi-institution scheduler manager in `internal/sync/scheduler.go` (reusing `internal/scheduler`):
  - Replace single-job `NewScheduler` with a manager (`Scheduler` / `NewScheduler`) that keeps the exact same blocking `Run(ctx context.Context)` contract for `main.go` and manages one child `*scheduler.Scheduler` goroutine per active Plaid institution (tracked via `sync.WaitGroup` + `wg.Go`):
    - Reconciles on startup and on every `changes` wakeup from `Notifier.SubscribeSync()` (plus retries after 1 minute if loading active items or settings fails).
    - Loads active Plaid items (`reader.Plaid.ListItemsWithLinks(ctx)`) and `SyncSettings` (`reader.InstanceSettings.GetSync(ctx)`).
    - Spawns a child `*scheduler.Scheduler` (using `internal/scheduler.New` with `Name: "sync:" + item.ID.String()`, per-item `childCtx`, and per-item `childChanges`) for newly enabled/active items, calling `syncer.SyncPlaidItem(ctx, item.ID)` (wrapping `ErrSyncInProgress` with `scheduler.ErrSkipped`).
    - Tracks each running child's last-seen `InstitutionSyncSettings`; only signals `childChanges` when that specific institution's settings actually changed, so saving Institution B never resets Institution A's countdown timer.
    - Cancels and cleans up child goroutines for institutions that are removed or no longer have active links.
    - On parent `ctx` cancellation (`SIGINT`/`SIGTERM`), cancels all children and waits for all in-flight syncs via `wg.Wait()` before returning.
  - Wire in `main.go` (passing item-lister and settings-loader callbacks to `budgetsync.NewScheduler`).
- Tests (`testing/synctest`, `t.Parallel()`, `t.Context()`, `wg.Go`, no log assertions, mockery mocks per repo conventions):
  - `internal/sync/orchestrator_test.go`: concurrent sync of two different Plaid items both succeed; concurrent sync of the same Plaid item returns `ErrSyncInProgress`; concurrent sync-all returns `ErrSyncInProgress`; FinanceKit remains untouched.
  - `internal/sync/scheduler_test.go`: two institutions tick on independent intervals (e.g. 60m and 120m); updating Institution B does not reset Institution A's timer; disabling Institution A stops only A while B keeps ticking; removing an institution stops its child scheduler; `ErrSyncInProgress` skips without stopping future ticks; cancelling parent `ctx` drains all active child schedulers cleanly.

Acceptance: `make format` and `go test -race ./...` pass; verified in `budget-stack` (`make start-local`) that per-institution settings reload without restart and `docker compose stop` logs a clean shutdown.

### P5-W1 Regenerate web client and update settings models, queries, and form helpers

- Wait on the Phase 5 `budget-server` release tag (containing the updated `settings.v1` proto).
- Bump `buf.gen.yaml` tag to that release and run `pnpm generate` (only `settings/v1` regenerated).
- Update `src/connectRPC/types.ts` to re-export `InstitutionSyncSettings`, `UpdateInstitutionSyncSettings`, and their schemas.
- Update `src/models/settings.ts` (+ `settings_test.ts`, `src/models/index.ts`):
  - `InstitutionSyncSettings` (`institutionId`, `institutionName`, `accountNames`, `enabled`, `intervalMinutes`, `timeoutMinutes`), `UpdateInstitutionSyncSettingsInput` (`institutionId`, `enabled`, `intervalMinutes`, `timeoutMinutes`), `SyncSettings` (`institutions: InstitutionSyncSettings[]`), `InstanceSettings` (`sync: SyncSettings`), and `mapInstitutionSyncSettings` / `mapSyncSettings` / `mapInstanceSettings`.
- Update `src/queries/settings.ts` (+ `settings.test.tsx`):
  - `settingsQueries.instance()` returns mapped `InstanceSettings` with `sync.institutions`.
  - `settingsMutations.updateSync` accepts `UpdateInstitutionSyncSettingsInput` and sends `{ namespace: { case: "sync", value: input } }`, invalidating `settingsQueries.all()`.
- Update `src/components/Settings/syncSettingsForm.ts` (+ `syncSettingsForm.test.ts`):
  - Keep the existing validation rules (`MIN_SYNC_INTERVAL_MINUTES = 60`, `MIN_SYNC_TIMEOUT_MINUTES = 1`, `MAX_SYNC_TIMEOUT_MINUTES = 60`, `timeout < interval`, enforced whether enabled or disabled) and adapt `fromSyncSettings` / `toUpdateInstitutionSyncSettings(institutionId, values)` to work on `InstitutionSyncSettings` / `UpdateInstitutionSyncSettingsInput`.

Acceptance: `pnpm lint` (on `src`), `pnpm test`, and `pnpm build` pass.

### P5-W2 Repurpose **Automatic sync** section with per-institution subsections

- Update `src/components/Settings/SettingsView.tsx` and `src/components/Settings/SyncSettingsSection.tsx`, and add `src/components/Settings/InstitutionSyncCard.tsx`:
  - Remove the global sync form; inside the **Automatic sync** `SectionCard`, keep the description ("Sync bank accounts connected through Plaid on a schedule. Apple Wallet accounts sync from the iPhone app.").
  - When `institutions` is empty, render a clean empty state (e.g. "No Plaid institutions connected yet. Connect a bank account on the Accounts page to configure automatic sync.").
  - Otherwise render one `InstitutionSyncCard` per institution (remounted via `key` scoped to that institution's saved fields, no `useEffect`), showing:
    - Institution heading (`institution.institutionName`) and secondary linked-accounts subtitle (`institution.accountNames.join(", ")` when non-empty).
    - **Sync automatically** `Switch`.
    - **How often (minutes)** `NumberInput` (`hideControls`, `allowDecimal={false}`, `allowNegative={false}`, `clampBehavior="none"`).
    - **Sync timeout (minutes)** `NumberInput` (`hideControls`, `allowDecimal={false}`, `allowNegative={false}`, `clampBehavior="none"`).
    - Dismissible error `Alert` (`title="Could not save sync settings"`) scoped to that institution's save failure.
    - **Save** button (`loading={mutation.isPending}`) submitting only that institution via `settingsMutations.updateSync`.
- Update/add tests (`SettingsView.test.tsx`, `SyncSettingsSection.test.tsx`, `InstitutionSyncCard.test.tsx`):
  - Empty state when no Plaid institutions are linked.
  - Renders a subsection per institution with institution name, linked account names, and stored values.
  - Saving one institution sends only that institution's `institutionId` and values without disturbing unsaved edits in another institution's subsection.
  - Invalid minute inputs show field validation errors without calling the RPC; rejected save shows the dismissible error alert.

Acceptance: `pnpm lint` (on `src`), `pnpm test`, and `pnpm build` pass; verified in `budget-stack` (`make start-local`) that per-institution settings survive both a page reload and a `budget-server` restart.

### P5-H1 Deploy and configure per-institution schedules in production

Human task:
- Deploy the `budget-server` release, then the web release.
- On production **Settings → Automatic sync**, enable and set the desired interval (in minutes) and sync timeout for each Plaid institution.

## Exit check

- Each Plaid institution appears in its own subsection under **Settings → Automatic sync** (no global sync fields) and runs on its own configured interval without restarting `budget-server`.
- Updating one institution's interval or disabling it does not reset another institution's timer and survives a `budget-server` restart.
- Two different institutions ticking at the same time both sync cleanly without returning `sync already in progress`.
- Clicking **Sync** on an institution while its scheduled tick is running returns `sync already in progress` cleanly (and vice versa).
- FinanceKit accounts remain untouched and do not appear under Plaid automatic sync.
- Restarting `budget-server` logs a clean shutdown without aborting in-flight syncs.
