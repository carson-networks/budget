# Phase 3: settings foundation

[Overview](README.md) · [Working rules](working-rules.md) · Previous: [Phase 2](phase-2-web-ui-sync-button.md) · Next: [Phase 4](phase-4-automatic-scheduled-sync.md)

Read the working rules before starting any task here.

**Depends on:** Nothing beyond the current `budget-server` default branch. Independent of Phases 1 and 2.

**Outcome:** `budget-server` has general-purpose settings persistence in Postgres with two scopes: **instance settings**, which apply to everyone on the server, and **user settings**, which belong to one user. Later features add settings without migrations. The first namespace is `sync` (automatic sync on/off, interval, and per-run time limit), served by a new `settings.v1.SettingsService`. Nothing acts on the `sync` settings yet; the scheduler and the Settings page arrive in [Phase 4](phase-4-automatic-scheduled-sync.md), so users see no change in this phase.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [ ] | P3-S1 | `instance_settings` and `user_settings` tables, Bob models, and typed `InstanceSettings` storage handle | budget-server | Agent |
| [ ] | P3-S2 | `actions.IPostCommitAction` hook, `UpdateSyncSettings` action, and `internal/settings` change notifier | budget-server | Agent |
| [ ] | P3-S3 | `settings.v1.SettingsService` proto and Connect handlers for instance settings | budget-server | Agent |
| [ ] | — | Exit check passed | — | Human |

## Settings model

Every task in this phase builds toward this shape. Read it before starting.

- **Two scopes, two tables.** Instance settings are keyed by `namespace`; user settings by `(user_id, namespace)`. Each row stores one namespace's settings as a JSONB document.
- **Namespaces and JSONB stay private inside `internal/storage/settings`.** Callers never pass namespace strings, enums, or raw `[]byte` JSON documents. Storage exposes typed models via scoped handles: `reader.InstanceSettings.GetSync(ctx)` and `writer.InstanceSettings.UpdateSync(ctx, cfg)`.
- **One Go struct per setting.** For example, `settingsstore.SyncSettings` has JSON tags, a `DefaultSyncSettings()` constructor, and duration helpers (`Interval()`, `Timeout()`). It belongs to exactly one scope; user settings never override instance settings.
- **Defaults and decoding live in storage.** A missing row returns `DefaultSyncSettings()`. A stored document is decoded over a copy of defaults (`decodeOver`), so fields added later keep their default until saved. Unknown fields are ignored, so older documents and rollbacks keep working. Malformed JSON returns a wrapped error.
- **Each settings domain has its own operator action.** `actions.UpdateSyncSettings` owns validation (`ErrInvalidSyncSettings`), storage-model construction, transactional write, and optional post-commit notification via `IPostCommitAction.AfterCommit()`, which `Operator` runs only after commit succeeds. `internal/settings` holds the typed `Notifier` (`SubscribeSync` / `NotifySync`).
- **Adding a setting needs no migration.** Add a field to the struct, plus its proto field and UI. Adding a new setting namespace adds an unexported namespace constant, typed model/methods on the scoped storage handle, an operator action (with validation and optional `AfterCommit()` notify), notifier topic/methods, and a `oneof` case in the proto.
- **Writes go through the operator.** A save replaces the setting's whole document in one transaction, then notifies subscribers in-process only after the commit succeeds so running code (the Phase 4 scheduler) reloads it.
- **No users table exists yet.** Migration `000016` creates `user_settings` with `user_id` as a plain `UUID NOT NULL` and no foreign key (the migration that creates `users` must add `REFERENCES users(id) ON DELETE CASCADE`), and Bob generates the `user_settings` model. Public `UserSettings` Go handles, actions, and RPCs arrive together with the first user setting and request user identity.

## Tasks

### P3-S1 `instance_settings` and `user_settings` tables, Bob models, and typed `InstanceSettings` storage handle

- Add `scripts/db_migrations/migrations/000016_create_settings_tables.up.sql` and `.down.sql`:

  ```sql
  CREATE TABLE instance_settings (
      namespace  TEXT PRIMARY KEY,
      value      JSONB NOT NULL,
      updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
  );

  -- user_id gains REFERENCES users(id) ON DELETE CASCADE when the users table is added.
  CREATE TABLE user_settings (
      user_id    UUID NOT NULL,
      namespace  TEXT NOT NULL,
      value      JSONB NOT NULL,
      updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      PRIMARY KEY (user_id, namespace)
  );
  ```

  The down migration drops both tables.
- Run `make migrate` and `make generate` against the local stack's Postgres so Bob generates `instance_settings` and `user_settings` models. Commit the generated files.
- Add `internal/storage/settings/` following `internal/storage/apikey/`:
  - `model.go`: unexported `const instanceNamespaceSync = "sync"` (stored as-is in `instance_settings.namespace`, never rename without a migration), exported `SyncSettings{Enabled bool; IntervalMinutes int; TimeoutMinutes int}` with JSON tags, `DefaultSyncSettings()` returning `{Enabled: false, IntervalMinutes: 360, TimeoutMinutes: 5}`, and `Interval() time.Duration` / `Timeout() time.Duration`.
  - `reader.go`: `IInstanceSettingsReader` with `GetSync(ctx context.Context) (SyncSettings, error)`, `InstanceReader` + `NewInstanceReader(exec bob.Executor)`, and unexported generic `getInstance` / `decodeOver` helpers returning defaults on `sql.ErrNoRows` and decoding JSON over defaults (ignoring unknown fields, wrapping malformed JSON errors).
  - `writer.go`: `InstanceWriter` embedding `InstanceReader` + `NewInstanceWriter(tx bob.Tx)`, `UpdateSync(ctx context.Context, cfg SyncSettings) error`, and unexported `upsertInstance` marshaling the value to JSON and upserting into `bobgen.InstanceSettings` with `updated_at` updated on conflict.
- In `internal/storage/reader.go` and `writer.go`, add `InstanceSettings` to `Reader` (`settingsstore.IInstanceSettingsReader`) and `Writer` (`IInstanceSettingsWriter`, embedding `settingsstore.IInstanceSettingsReader` plus `UpdateSync`), and wire `NewWriterForTest` with `*MockIInstanceSettingsWriter`. Add `IInstanceSettingsWriter` (under `internal/storage`) and `IInstanceSettingsReader` (under `internal/storage/settings`) to `.mockery.yaml` and regenerate mocks.
- Add unit tests in `internal/storage/settings/reader_test.go`: `DefaultSyncSettings()` values and `Interval()` / `Timeout()` durations; `decodeOver` covering full JSON overriding defaults, missing field keeping default, unknown fields ignored, and malformed JSON returning an error.

Acceptance: `make format` and `go test ./...` pass; `make migrate` applies cleanly and the down migration reverses it in the local stack.

### P3-S2 `actions.IPostCommitAction` hook, `UpdateSyncSettings` action, and `internal/settings` change notifier

- Add optional post-commit action hook:
  - In `internal/operator/actions/action_base.go`, add `IPostCommitAction` with `AfterCommit()`.
  - In `internal/operator/operator.go`, inside `processItem`, right after `writer.Commit()` returns `nil`, invoke `postCommit.AfterCommit()` if the action implements `actions.IPostCommitAction`.
- Add `internal/settings/notifier.go`:
  - `Notifier` with `NewNotifier()`, `SubscribeSync() (<-chan struct{}, func())`, and `NotifySync()` (nil-safe). Backed internally by an unexported `type topic uint8` (`topicSync`) map and unexported `subscribe` / `notify` helpers. Each subscriber channel has a buffer of 1 and sends never block, so repeated updates collapse into one wake-up. `SubscribeSync`'s first caller is the Phase 4 scheduler (P4-S1).
- Add `internal/operator/actions/update_sync_settings.go`:
  - `ErrInvalidSyncSettings` (wrapped by every validation failure) so handlers can map it to `CodeInvalidArgument`.
  - `UpdateSyncSettings{IAction; Enabled bool; IntervalMinutes int; TimeoutMinutes int; Notifier *settings.Notifier}`.
  - `Perform(ctx context.Context, writer *storage.Writer) error`: validates before touching `writer` (requiring `IntervalMinutes >= 60` (no upper bound) whether or not `Enabled` is set, and `TimeoutMinutes` between `1` and `60` and less than `IntervalMinutes`, returning wrapped `ErrInvalidSyncSettings` on failure), then constructs `settingsstore.SyncSettings` and calls `writer.InstanceSettings.UpdateSync(ctx, ...)`.
  - `AfterCommit()`: calls `a.Notifier.NotifySync()`.
  - The timeout is a stored setting rather than an environment variable so every scheduler input comes from one place and can change without a redeploy.
- Tests (`operator_test.go`, `notifier_test.go`, and `update_sync_settings_test.go`):
  - `Operator.processItem`: action implementing `actions.IPostCommitAction` runs `Perform` → `Commit` → `AfterCommit` in order on success; `AfterCommit()` is skipped when `Perform()` returns an error (rollback path) or when `Commit()` returns an error.
  - `UpdateSyncSettings` validation (table-driven): accepts intervals of `60` and large values (e.g. `43200`) and rejects `0`, `59`, negative values, and invalid interval while disabled; accepts timeouts of `1` and `60` and rejects `0`, `61`, negative values, and timeout equal to interval (`60`/`60`); every rejection satisfies `errors.Is(err, ErrInvalidSyncSettings)` and never calls `writer.InstanceSettings.UpdateSync`.
  - `UpdateSyncSettings` behavior: valid `Perform` calls `writer.InstanceSettings.UpdateSync` with the constructed `settingsstore.SyncSettings` and does not notify until `AfterCommit()`; store error propagates; `AfterCommit()` signals `Notifier.SubscribeSync()`; nil `*settings.Notifier` does not panic.
  - `Notifier`: basic notify, multiple subscribers, repeated notifies collapse and never block, unsubscribe stops delivery, and nil `*Notifier` `NotifySync()` does not panic.

Acceptance: `make format` and `go test -race ./internal/operator/... ./internal/settings/... ./internal/storage/...` pass.

### P3-S3 `settings.v1.SettingsService` proto and Connect handlers for instance settings

This plan approves the `.proto` change; no separate sign-off is needed.

- Add `proto/settings/v1/settings.proto`:

  ```proto
  syntax = "proto3";

  package settings.v1;

  option go_package = "github.com/carson-networks/budget-server/internal/connecthandlers/gen/settings/v1";

  service SettingsService {
    rpc GetInstanceSettings(GetInstanceSettingsRequest) returns (GetInstanceSettingsResponse);
    rpc UpdateInstanceSettings(UpdateInstanceSettingsRequest) returns (UpdateInstanceSettingsResponse);
  }

  message SyncSettings {
    bool enabled = 1;
    int32 interval_minutes = 2;
    int32 timeout_minutes = 3;
  }

  // One field per instance namespace; every field is always populated (defaults when unsaved).
  message InstanceSettings {
    SyncSettings sync = 1;
  }

  message GetInstanceSettingsRequest {}

  message GetInstanceSettingsResponse {
    InstanceSettings settings = 1;
  }

  // Replaces exactly one namespace's document.
  message UpdateInstanceSettingsRequest {
    oneof namespace {
      SyncSettings sync = 1;
    }
  }

  message UpdateInstanceSettingsResponse {
    InstanceSettings settings = 1;
  }
  ```

  User settings RPCs (`GetUserSettings` / `UpdateUserSettings` with a `UserSettings` message) are added in the same service once requests carry a user identity.
- Regenerate Go code (`buf generate`) and commit it.
- Add `internal/connecthandlers/v1/settings/` following `internal/connecthandlers/v1/apikey/`:
  - `service.go` with `Service{Deps}` and `toProtoSync` (`settingsstore.SyncSettings` → `*pb.SyncSettings`); add `Notifier *settings.Notifier` to `connecthandlers.Deps`.
  - Change `connecthandlers.Deps.Storage` from `*storage.Storage` to an `IStorage` interface (`Read() *storage.Reader`) and add it to `.mockery.yaml`, so handlers read through `s.Storage.Read().InstanceSettings` and tests mock it. `*storage.Storage` still satisfies it, so existing handlers are unchanged.
  - `get_instance_settings.go`: reads directly via `s.Storage.Read().InstanceSettings.GetSync(ctx)` and maps `settingsstore.SyncSettings` to `*pb.SyncSettings`.
  - `update_instance_settings.go`: switches on the `oneof`. A missing `namespace` is `CodeInvalidArgument`. On `*pb.UpdateInstanceSettingsRequest_Sync`, logs `namespace = "sync"`, calls `s.Operator.Process(ctx, &actions.UpdateSyncSettings{Enabled: ..., IntervalMinutes: ..., TimeoutMinutes: ..., Notifier: s.Notifier})` directly, and reloads via `s.Storage.Read().InstanceSettings.GetSync(ctx)`. `actions.ErrInvalidSyncSettings` becomes `CodeInvalidArgument` with `.WithCause(err)`; other errors are `CodeInternal` with `.WithCause(err)`.
  - Log the namespace and outcome only.
- Register `SettingsService` in `api/connect.go` on the existing unauthenticated `connectServer`, alongside the other web services.
- Add `Notifier *settings.Notifier` to `ConnectServer` and pass it into `connecthandlers.Deps`. In `main.go`, create one `settings.Notifier` and pass it to `ConnectServer`; Phase 4 shares the same instance with the scheduler.
- Add a `SettingsService` case to `TestConnectServer_AuthRouting` in `api/connect_test.go` verifying `UpdateInstanceSettings` with an empty request returns `CodeInvalidArgument` (not `CodeUnauthenticated`), consistent with the other unauthenticated web services.
- Handler tests use `MockIStorage` returning a `storage.Reader` whose `InstanceSettings` is a `MockIInstanceSettingsReader`; no database. Cover: get returns defaults when nothing is saved; get reflects a saved value; get reader error is `CodeInternal`; update passes `&actions.UpdateSyncSettings{Enabled: ..., IntervalMinutes: ..., TimeoutMinutes: ..., Notifier: n}` to `Operator.Process` and returns the reloaded value; `actions.ErrInvalidSyncSettings` returned by `Operator.Process` maps to `CodeInvalidArgument`; generic error returned by `Operator.Process` maps to `CodeInternal`; missing `oneof` returns `CodeInvalidArgument` without calling `Operator.Process`.

Acceptance: `make format` and `go test ./...` pass; in `budget-stack` (`make start-local`), calling `GetInstanceSettings` returns the defaults and `UpdateInstanceSettings` persists across a `budget-server` restart.

## Exit check

Run after the phase's `budget-server` release is deployed. Phase 4's web tasks generate their client from this release's tag.

- The production database has empty `instance_settings` and `user_settings` tables after the deploy, and the migration left every existing table untouched.
- In production, `GetInstanceSettings` (called through the `/api` route, as the web app does) returns the defaults: `sync.enabled` is `false`, `sync.interval_minutes` is `360`, and `sync.timeout_minutes` is `5`.
- In `budget-stack` (`make start-local`, on the released version), `UpdateInstanceSettings` with an interval of `59` is rejected with `invalid_argument`, a valid value is returned by the next `GetInstanceSettings`, and that value survives restarting the `budget-server` container.
