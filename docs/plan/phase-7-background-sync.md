# Phase 7: background sync

[Overview](README.md) · [Working rules](working-rules.md) · [Sync contract](sync-contract.md) · Previous: [Phase 6](phase-6-after-first-insert.md) · Next: [Phase 8](phase-8-web-ui.md)

Read the working rules before starting any task here.

**Depends on:** `P5-A1` (and `P4b-A2` already put `WakeCoordinator`, `ScheduleStore`, and `LoggingBudgetAPI` in place). No server work, so it can run alongside phase 6; the exit check needs phase 6 deployed. See [Parallel work](README.md#parallel-work).

**Outcome:** new transactions reach `budget-server` on the chosen interval with the app closed and the phone in a pocket, and the Accounts tab surfaces a stale warning when background sync stops keeping up.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [ ] | P7-A1 | Sync from the delivery extension | budget | Agent |
| [ ] | P7-A2 | Background refresh | budget | Agent |
| [ ] | P7-A3 | Sync schedule settings and stale banner | budget | Agent |
| [ ] | — | Exit check passed | — | Human |

No server changes. Every trigger runs the same `SyncEngine.run`; this phase only adds callers and schedule polish.

## Triggers

| Trigger | When | Role |
|---|---|---|
| FinanceKit background delivery | Wallet data changed, within the chosen `hourly` / `daily` / `weekly` window | Primary |
| `BGAppRefreshTask` | When iOS grants it; requested at the matching interval | Backup when background delivery is delayed, and retries changes still behind a server token after an offline or timed-out wake |
| App becomes active | Every open, throttled to five minutes | Guaranteed |
| **Sync Now** | On demand (and pull-to-refresh) | Manual |

## Tasks

### P7-A1 Sync from the delivery extension

- `didReceiveData(for:)` builds `Dependencies.live()` and runs `SyncEngine.run(trigger: .backgroundDelivery)` through `WakeCoordinator` (serializing overlapping `didReceiveData(for:)` wakes so a second wake never overwrites an in-flight handle). It shares Keychain settings, `schedule.json`, and `call-log.json` (`LoggingBudgetAPI`) with the app through the App Group (`group.net.carsonnetworks.OpenPersonalFinance`), while concurrent app/extension syncs coordinate safely on `budget-server` via Postgres row locking and `sync_version` CAS (`Aborted` exits quietly).
- `willTerminate()` calls `WakeCoordinator.cancelAll()` (bounded by its short grace timeout) before returning so `LoggingBudgetAPI` finishes appending any in-flight `APICallEntry` to `call-log.json` before the extension exits. The engine checks for cancellation between batches and between accounts, so it always stops on a committed boundary.
- A run budget: stop starting new batches after a fixed time (20 seconds) and leave remaining chunks behind the server's saved `transaction_token` for the next trigger.
- Locked phone: `.dataUnavailable` ends the run quietly as "will retry" without marking anything as failed.

Acceptance: engine tests for cancellation at each boundary and for the 20 s time budget (confirming server tokens stay at the last committed chunk); tests for overlapping extension wakes and `willTerminate()` awaiting cleanup; a test that concurrent app-style and extension-style engines serialize safely through `sync_version` CAS (`Aborted` on conflict); the extension still links only the `Live` product and its entry point holds no logic.

### P7-A2 Background refresh

- `BGAppRefreshTask`: handled via `.backgroundTask(.appRefresh(...))` on the app's scene (SwiftUI cancels the task automatically on expiration) and rescheduled with `BGTaskScheduler.shared.submitTaskRequest(_:)` after every run and on app backgrounding, using `earliestBeginDate` derived from the saved `SyncFrequency` (or skipping scheduling when set to **Manual Only**). Its handler runs `SyncEngine.run(trigger: .backgroundRefresh)` with the same 20 s time budget and cancellation handling as the extension.

Acceptance: tests for the pure reschedule interval calculation in `Domain` (including `manualOnly` disabling scheduling), and for `.backgroundTask(.appRefresh(...))` running `SyncEngine` with trigger `.backgroundRefresh` and clean cancellation handling.

### P7-A3 Sync schedule settings and stale banner

- Settings → Sync Schedule: **Hourly**, **Daily**, **Weekly**, **Manual Only** (extending `SyncFrequency`, `SyncFrequencyModel`, and `SyncFrequencySection` from phase 1/4b, talking directly to `ScheduleStoring` and `BackgroundDeliveryControl`—no middleman wrapper). Saving applies `BackgroundDeliveryControl` (calling `disableAllBackgroundDelivery` for **Manual Only**) and updates `BGAppRefreshTask` scheduling to match (1 hour, 6 hours, 24 hours, or off).
- Re-applied at every launch, since FinanceKit does not report the registered frequency back.
- Plain-language note under the picker: iOS decides the exact timing, and Background App Refresh must be on for the app. Show a warning row when `UIBackgroundRefreshStatus` is not `.available` (unless **Manual Only** is selected).
- The Accounts tab shows a stale-sync banner when any owned syncing account's server `lastSyncedAt` passes twice the chosen interval (at least 48 hours), hidden when **Manual Only** is selected.

Acceptance: unit tests for the interval mapping and stale threshold calculation in `Domain`; `SyncFrequencyModelTests` and `AccountsModelTests` for **Manual Only**, the Background App Refresh warning, and the stale-sync banner.

## Exit check

- With the schedule on **Hourly** and the app force-closed, a purchase appears in the web UI without opening the app. Note how long it took.
- With the phone off the network at the time of a wake, the purchase arrives after the network returns, without opening the app.
- Over 48 hours, Diagnostics' **Server Call Log** shows background `ListAccounts` / `PushChanges` calls and no unretried failures.
- Switching to **Manual Only** stops background runs.
