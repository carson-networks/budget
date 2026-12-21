# Settings

General-purpose persisted settings in `budget-server` (`settings.v1.SettingsService`) and the web Settings UI (`budget`).

## Decisions

### 1. Persisted server settings vs. local UI preferences

- Settings that the server acts on or that must survive restarts and follow devices live in Postgres.
- Purely local browser preferences (e.g., color scheme, sidebar state) stay in `localStorage` via Zustand (`spec/arch.md`).
- Scheduler configuration lives strictly in persisted settings—there are no `SYNC_*` environment variables.

### 2. Two scopes in two tables

- `instance_settings (namespace TEXT PRIMARY KEY, value JSONB NOT NULL, updated_at TIMESTAMPTZ)` holds server-wide settings.
- `user_settings (user_id UUID NOT NULL, namespace TEXT NOT NULL, value JSONB NOT NULL, updated_at TIMESTAMPTZ, PRIMARY KEY (user_id, namespace))` reserves per-user storage.
- Separate tables avoid nullable `user_id` keys and let `user_settings` add `REFERENCES users(id) ON DELETE CASCADE` when a `users` table is introduced. Each namespace belongs to exactly one scope; user settings never override instance settings.

### 3. Typed JSONB documents, private to storage

- Namespace strings (e.g. `instanceNamespaceSync = "sync"`) and JSONB serialization stay internal to `internal/storage/settings`. Callers use typed handles (`reader.InstanceSettings.GetSync`, `writer.InstanceSettings.UpdateSync`).
- Each namespace maps to a Go struct (`SyncSettings{ Plaid ProviderSyncSettings }`). Adding fields requires no DB migration; unknown JSON fields are ignored on decode.
- **Zero-value storage defaults:** When no row exists, `GetSync` returns Go's zero value (`enabled: false`, `interval_minutes: 0`, `timeout_minutes: 0`), ensuring fresh environments never run automatic syncs unexpectedly.

### 4. Per-provider sync settings and validation

- Sync configuration is keyed by pull provider (`SyncSettings.Plaid` of type `ProviderSyncSettings{Enabled, IntervalMinutes, TimeoutMinutes}`), allowing future pull providers to schedule independently.
- `actions.UpdateSyncSettings` validates before writing (`ErrInvalidSyncSettings` → `connect.CodeInvalidArgument`):
  - When `enabled == true`: both `interval_minutes` and `timeout_minutes` are required (non-zero).
  - Any non-zero `interval_minutes` must be `>= 60`.
  - Any non-zero `timeout_minutes` must be `1..60`.
  - When both are positive, `timeout_minutes < interval_minutes`.
  - When `enabled == false`, zeros are permitted.

### 5. Post-commit live reload without restart

- Writes run through `Operator` in a DB transaction. `actions.IPostCommitAction` (`AfterCommit()`) runs only after `writer.Commit()` succeeds.
- `UpdateSyncSettings.AfterCommit()` calls `settings.Notifier.NotifySync()`.
- `internal/settings.Notifier` fans out to buffered-1 non-blocking channels (`SubscribeSync`), collapsing rapid updates into a single wake-up for in-process subscribers (currently `NewPlaidScheduler`). No cross-process broker is needed for a single server process.

### 6. Single proto service and web Settings UI

- `proto/settings/v1/settings.proto` defines one service (`SettingsService`) on the unauthenticated web Connect server:
  - `GetInstanceSettings` returns all instance namespaces in `InstanceSettings`.
  - `UpdateInstanceSettings` replaces one namespace at a time via a `oneof` (`SyncSettings sync = 1`).
- User-settings RPCs wait until web requests carry user identity.
- In `budget`:
  - `settingsQueries.instance()` and `settingsMutations.updateSync` (`src/queries/settings.ts`) own server state with `invalidatesOnSettled(settingsQueries.all())`.
  - `src/models/settings.ts` defines fallback client defaults (`360` min / `5` min) when a wire message is absent; `ProviderSyncCard` displays placeholders (`360` / `5`), disables the numeric minute inputs while **Sync automatically** is off, enables **Save** only when dirty, validates with `syncSettingsForm.ts` on submit, and remounts via React `key` when saved server values change.
