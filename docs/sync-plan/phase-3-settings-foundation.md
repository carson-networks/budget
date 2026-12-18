# Phase 3: settings foundation

[Overview](README.md) · [Working rules](working-rules.md) · Previous: [Phase 2](phase-2-web-ui-sync-button.md) · Next: [Phase 4](phase-4-automatic-scheduled-sync.md)

Read the working rules before starting any task here.

**Depends on:** Nothing beyond the current `budget-server` default branch. Independent of Phases 1 and 2.

**Outcome:** `budget-server` has general-purpose settings persistence in Postgres with two scopes: **instance settings**, which apply to everyone on the server, and **user settings**, which belong to one user. Later features add settings without migrations. The first namespace is `sync` (automatic sync on/off, interval, and per-run time limit), served by a new `settings.v1.SettingsService`. Nothing acts on the `sync` settings yet; the scheduler and the Settings page arrive in [Phase 4](phase-4-automatic-scheduled-sync.md), so users see no change in this phase.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [ ] | P3-S1 | `instance_settings` and `user_settings` tables, Bob models, and storage readers/writers | budget-server | Agent |
| [ ] | P3-S2 | `internal/settings`: scoped typed settings, `SyncSettings`, operator actions, and change notifier | budget-server | Agent |
| [ ] | P3-S3 | `settings.v1.SettingsService` proto and Connect handlers for instance settings | budget-server | Agent |
| [ ] | — | Exit check passed | — | Human |

## Settings model

Every task in this phase builds toward this shape. Read it before starting.

- **Two scopes, two tables.** Instance settings are keyed by `namespace`; user settings by `(user_id, namespace)`. Each row stores one namespace's settings as a JSONB document.
- **Namespaces are scoped storage enums.** `settingsstore.InstanceNamespace` (with `InstanceNamespace_Sync = "sync"`) and `settingsstore.UserNamespace` are separate string-backed enum types, so the `TEXT` columns stay readable, no caller passes a bare string, and an instance namespace cannot be passed to a user-scope storage or notifier call. Adding a namespace adds a constant to the matching scope's enum.
- **One Go struct per namespace.** A namespace (for example `sync`) is a struct in `internal/settings` with JSON tags, a `Defaults()` constructor, and a `Validate()` method. It belongs to exactly one scope. User settings never override instance settings.
- **Scope is checked at compile time.** Instance namespaces implement `InstanceNamespace` and user namespaces implement `UserNamespace`, each with an unexported marker method. `LoadInstance[T InstanceNamespace]` cannot be called with a user namespace.
- **Defaults live in code, not in the database.** A missing row means "all defaults". A stored document is decoded over `Defaults()`, so fields added later keep their default until saved. Unknown fields are ignored, so older documents and rollbacks keep working.
- **Adding a setting needs no migration.** Add a field to the struct, plus its proto field and UI. Adding a namespace means adding a struct and a `oneof` case in the proto.
- **Writes go through the operator.** A save replaces the namespace's whole document in one transaction, then notifies subscribers in-process so running code (the Phase 4 scheduler) reloads it.
- **No users table exists yet.** `user_settings.user_id` is a plain `UUID NOT NULL` with no foreign key. The migration that creates `users` must add `REFERENCES users(id) ON DELETE CASCADE`. User-scope storage and `LoadUser` / `SaveUser` are built and unit-tested here ahead of their first caller (an approved exception to the "add API with its caller" rule). No user-settings RPC is added until requests carry a user identity.

## Tasks

### P3-S1 `instance_settings` and `user_settings` tables, Bob models, and storage readers/writers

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
  - `model.go`: `type InstanceNamespace string` with `InstanceNamespace_Sync InstanceNamespace = "sync"`, `type UserNamespace string` (constants added alongside the first user namespace), plus `InstanceSetting{Namespace InstanceNamespace; Value []byte; UpdatedAt time.Time}` and `UserSetting{UserID uuid.UUID; Namespace UserNamespace; Value []byte; UpdatedAt time.Time}`. `Value` is the raw JSON document; this package does not decode it.
  - `reader.go`: `GetInstance(ctx, namespace InstanceNamespace) (*InstanceSetting, error)` and `GetUser(ctx, userID, namespace UserNamespace) (*UserSetting, error)`, each returning `nil, nil` when no row exists.
  - `writer.go`: `UpsertInstance(ctx, namespace InstanceNamespace, value []byte) error` and `UpsertUser(ctx, userID, namespace UserNamespace, value []byte) error`, each inserting or replacing `value` and setting `updated_at = NOW()` on conflict.
- In `internal/storage/reader.go` and `writer.go`, add `Settings` to `Reader` and `Writer`, an `ISettingsWriter` interface (both get methods plus both upserts), and `NewWriterForTest` wiring. Add `ISettingsWriter` to `.mockery.yaml` and regenerate mocks. Also add an `ISettingsReader` interface in `internal/storage/settings/` (as `IPlaidReader` does) so P3-S2 can test against a mock reader.

Acceptance: `make format` and `go test ./...` pass; `make migrate` applies cleanly and the down migration reverses it in the local stack.

### P3-S2 `internal/settings`: scoped typed settings, `SyncSettings`, operator actions, and change notifier

- Add `internal/settings/settings.go`:
  - `InstanceNamespace` (requiring `Namespace() settingsstore.InstanceNamespace`, `Validate() error`, and unexported `instanceScope()`) and `UserNamespace` (requiring `Namespace() settingsstore.UserNamespace`, `Validate() error`, and unexported `userScope()`).
  - `LoadInstance[T InstanceNamespace](ctx, reader settingsstore.ISettingsReader, defaults T) (T, error)` and `LoadUser[T UserNamespace](ctx, reader, userID uuid.UUID, defaults T) (T, error)`: return `defaults` when no row exists; otherwise `json.Unmarshal` the stored value over a copy of `defaults`. Unknown fields are ignored. A document that does not decode is an error.
  - `ErrInvalid` (wrapped by every `Validate()` failure) so handlers can map it to `CodeInvalidArgument`.
- Add `internal/settings/sync.go`:
  - ``SyncSettings{Enabled bool `json:"enabled"`; IntervalMinutes int `json:"interval_minutes"`; TimeoutMinutes int `json:"timeout_minutes"`}``, the instance namespace `settingsstore.InstanceNamespace_Sync`.
  - `DefaultSyncSettings()` returns `{Enabled: false, IntervalMinutes: 360, TimeoutMinutes: 5}`. Automatic sync stays off until someone turns it on, so a fresh local stack never polls Plaid.
  - `Validate()` requires `IntervalMinutes` between `15` and `10080` (one week), whether or not `Enabled` is set, so a typo cannot hammer Plaid. It requires `TimeoutMinutes` between `1` and `60`, and less than `IntervalMinutes`, so one run always ends before the next is due.
  - `Interval() time.Duration` and `Timeout() time.Duration`.
  - The timeout is a stored setting rather than an environment variable so every scheduler input comes from one place and can change without a redeploy.
- Add operator actions in `internal/operator/actions/`:
  - `SetInstanceSettings{Namespace settingsstore.InstanceNamespace; Value []byte}` → `writer.Settings.UpsertInstance`.
  - `SetUserSettings{UserID uuid.UUID; Namespace settingsstore.UserNamespace; Value []byte}` → `writer.Settings.UpsertUser`.
  - Add helpers in `internal/settings`: `SaveInstance[T InstanceNamespace](ctx, op, notifier, value T) error` and `SaveUser[T UserNamespace](ctx, op, notifier, userID, value T) error`. Each validates, encodes as JSON, and runs the matching action through the operator.
- Add `internal/settings/notifier.go`:
  - `Notifier` with `SubscribeInstance(namespace settingsstore.InstanceNamespace) (<-chan struct{}, func())`, `NotifyInstance(namespace settingsstore.InstanceNamespace)`, `SubscribeUser(namespace settingsstore.UserNamespace) (<-chan struct{}, func())`, and `NotifyUser(namespace settingsstore.UserNamespace)`. Instance and user scopes are keyed separately so identical strings never collide. Each subscriber channel has a buffer of 1 and sends never block, so repeated saves collapse into one wake-up. `SubscribeInstance`'s first caller is the Phase 4 scheduler (P4-S1).
  - `SaveInstance` / `SaveUser` take the notifier and call `NotifyInstance` / `NotifyUser` only after the operator commits.
- Tests (`settings_test.go`, `sync_test.go`, `notifier_test.go`, and action tests):
  - Missing row returns defaults for both scopes.
  - A stored document with a missing field keeps that field's default; unknown fields are ignored; malformed JSON is an error.
  - A user-scope round trip with a fixed test UUID loads and saves through `UpsertUser` / `GetUser` mocks.
  - `SyncSettings.Validate` accepts intervals of `15` and `10080` and rejects `0`, `14`, `10081`, and negative values; accepts timeouts of `1` and `60` and rejects `0`, `61`, and a timeout equal to the interval; every rejection satisfies `errors.Is(err, settings.ErrInvalid)`.
  - A failed operator run does not notify; a successful one notifies once; two saves before a read collapse into one wake-up.

Acceptance: `make format` and `go test -race ./internal/settings/... ./internal/operator/...` pass.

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
  - `service.go` with `Service{Deps}`; add `Notifier *settings.Notifier` to `connecthandlers.Deps`.
  - Change `connecthandlers.Deps.Storage` from `*storage.Storage` to an `IStorage` interface (`Read() *storage.Reader`) and add it to `.mockery.yaml`, so handlers read through `s.Storage.Read().Settings` and tests mock it. `*storage.Storage` still satisfies it, so existing handlers are unchanged.
  - `get_instance_settings.go`: loads every instance namespace (`LoadInstance` with each default) and maps it to `InstanceSettings`.
  - `update_instance_settings.go`: switches on the `oneof`. A missing `namespace` is `CodeInvalidArgument`. Maps proto to the Go struct, calls `SaveInstance`, and returns the freshly loaded `InstanceSettings`. `settings.ErrInvalid` becomes `CodeInvalidArgument` with the validation message; other errors are `CodeInternal`.
  - Log the namespace and outcome only.
- Register `SettingsService` in `api/connect.go` on the existing unauthenticated `connectServer`, alongside the other web services.
- Add `Notifier *settings.Notifier` to `ConnectServer` and pass it into `connecthandlers.Deps`. In `main.go`, create one `settings.Notifier` and pass it to `ConnectServer`; Phase 4 shares the same instance with the scheduler.
- Tests use `MockIStorage` returning a `storage.Reader` whose `Settings` is a `MockISettingsReader`; no database. Cover: get returns defaults when nothing is saved; get reflects a saved value; update persists, notifies `InstanceNamespace_Sync`, and returns the new value; invalid interval returns `CodeInvalidArgument` and does not save; missing `oneof` returns `CodeInvalidArgument`.

Acceptance: `make format` and `go test ./...` pass; in `budget-stack` (`make start-local`), calling `GetInstanceSettings` returns the defaults and `UpdateInstanceSettings` persists across a `budget-server` restart.

## Exit check

Run after the phase's `budget-server` release is deployed. Phase 4's web tasks generate their client from this release's tag.

- The production database has empty `instance_settings` and `user_settings` tables after the deploy, and the migration left every existing table untouched.
- In production, `GetInstanceSettings` (called through the `/api` route, as the web app does) returns the defaults: `sync.enabled` is `false`, `sync.interval_minutes` is `360`, and `sync.timeout_minutes` is `5`.
- In `budget-stack` (`make start-local`, on the released version), `UpdateInstanceSettings` with an interval of `14` is rejected with `invalid_argument`, a valid value is returned by the next `GetInstanceSettings`, and that value survives restarting the `budget-server` container.
