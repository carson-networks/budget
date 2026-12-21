# FinanceKit iOS App (`OpenPersonalFinance`)

Architecture and design decisions for the iPhone app, background delivery extension, and `OpenPersonalFinanceKit` Swift package in `ios/`. Coding and style rules live in [ios/best-practices.md](../ios/best-practices.md); release/signing ops live in [iOS releases](ios-release.md).

## Decisions

### 1. Platform, toolchain, and committed Xcode project

- **Targets:** `OpenPersonalFinance` (`net.carsonnetworks.OpenPersonalFinance`, 3-tab SwiftUI app: `Accounts`, `Diagnostics`, `Settings` + `Onboarding`) and `OpenPersonalFinanceDelivery` (`net.carsonnetworks.OpenPersonalFinance.Delivery`, `com.apple.financekit.background-delivery` extension).
- **Toolchain:** iOS 27 minimum, iPhone only, Swift 6.4 (Swift 6 language mode with strict concurrency), Xcode 27.2 locally and on GitHub's `xcode-27` runner.
- **No project generator:** `ios/OpenPersonalFinance.xcodeproj` is committed in Xcode 27's `project.xcproj` format with folder-synchronized groups. Generated Connect/SwiftProtobuf code (`BudgetClient/Gen`) is committed and pinned to a `budget-server` release tag via `ios/buf.gen.yaml`.
- **Zero-warning policy:** Swift/Clang warnings are errors; `make -C ios lint` enforces import and modeling rules via `ast-grep`.

### 2. Strict package boundaries and canonical `Domain` model

All testable logic lives in `ios/OpenPersonalFinanceKit` with compiler-enforced target boundaries:

```
App target ──► Features, Live, Fakes
Extension  ──► Live
Features, Sync, Storage, Fakes ──► Domain
Live ──► Sync, Storage, FinanceKitSource, BudgetClient ──► Domain
```

- **`Domain`** holds canonical non-`Codable` value types (`Decimal`, `UUID`, `Date`, `URL`), two domain edge errors (`FinanceDataError`, `BudgetAPIError`), pure helpers (`AccountJoin`, `SyncStaleness`, `BackgroundRefreshSchedule`, `SyncThrottle`), and port protocols (`FinanceDataSource`, `BackgroundDeliveryControl`, `BudgetAPI`, `SettingsStoring`, `ScheduleStoring`, `CallLogStoring`, `PauseStateStoring`, `SyncRunning`).
- **`FinanceKitSource`** is the only package target that imports `FinanceKit` (besides the extension entry point for its base class). Drops `.memo` transactions at the boundary.
- **`BudgetClient`** is the only target that imports `connect-swift` / `swift-protobuf`; generated code uses `Visibility=Internal` and maps `ConnectError` → `BudgetAPIError`.
- **`Features`** (`@Observable`, `@MainActor`) depends directly on `Domain` port protocols—no pass-through middleman wrapper services.
- **`Fakes`** uses pure Swift sample builders (no bundled JSON fixtures) to drive unit tests, previews, and Simulator runs (FinanceKit returns no data in the Simulator).

### 3. Direct snapshot reads and chunked transaction streaming

- Accounts, current balances, and Diagnostics transaction views use direct FinanceKit snapshot queries (`accounts(query:)`, `accountBalances(query:)`, `transactions(query:)`).
- Incremental transaction sync streams `transactionHistory(forAccountID:since:isMonitoring:)` straight through `SyncEngine` without lookahead merging:
  - Each `FinanceStore.Changes` chunk is split into batches of at most `500` items.
  - `next_transaction_token` is attached only on the final sub-batch of a chunk so mid-chunk interruptions replay cleanly from the previous chunk boundary.
  - After chunks finish, one uniform trailing `PushChanges` sends `balance_snapshot`, `credit_limit` (liability only), and `reconcile.present_transaction_ids` (when `needs_reconcile` is true).
- Error handling in `SyncEngine`:
  - `Unauthenticated` stops the run and surfaces a settings banner.
  - `Aborted` (version conflict from concurrent app/extension sync) exits that account quietly.
  - `.invalidToken` calls `ResetAccountSync` and restarts that account once from `nil`.
  - `.dataUnavailable` (locked phone) exits quietly as "retry later".
  - 3 consecutive `InvalidArgument` rejections on an account pause automatic pushes for that account in `pause-state.json` (without blocking other accounts) until manual sync, full resync, or an app version update.

### 4. Minimal App Group storage (no SQLite / GRDB)

Because transaction history tokens and sync cursors live on `budget-server`, local state is minimal and shared via App Group `group.net.carsonnetworks.OpenPersonalFinance`:

- **Keychain (`SettingsStore`):** Endpoint URL (`https`, except `localhost` in debug) and Bearer API key stored with `kSecAttrAccessibleAfterFirstUnlock` (so the extension reads while locked, and encrypted device backups carry keys over) and `kSecAttrAccessGroup` set to the App Group ID. Never written to files or logs.
- **Atomic JSON files (`completeUntilFirstUserAuthentication`):**
  - `schedule.json` (`ScheduleStore`): selected sync frequency.
  - `call-log.json` (`CallLog`): last 200 sanitized RPC entries written by `LoggingBudgetAPI` under `NSFileCoordinator` (counts/durations/codes only; never keys, amounts, or merchants).
  - `pause-state.json` (`PauseStateStore`): consecutive `InvalidArgument` pause tracking per account and app version.
- Each store maps `Domain` types to private `Codable` file structs. No local `SyncLease` is needed because Postgres row locking + `sync_version` CAS serialize concurrent app/extension syncs.

### 5. Background triggers, time budgets, and entitlements

| Trigger | Schedule / Behavior |
|---|---|
| FinanceKit background delivery extension | Primary (`hourly`, `daily`, `weekly`, or `off`); re-registered at launch since FinanceKit doesn't report current registration |
| `BGAppRefreshTask` | Backup (`1h` / `6h` / `24h` / `off` via `BackgroundRefreshSchedule`) for delayed delivery or offline retries |
| App becomes active | Foreground sync throttled to `10s` (`SyncThrottle`) |
| **Sync Now** / pull-to-refresh / post-link | Immediate manual sync |

- Both background runners (`BackgroundDeliveryRunner`, `BackgroundRefreshRunner`) use `WakeCoordinator` with a `20s` run budget and `3s` termination grace period so `willTerminate()` drains cleanly on a committed batch boundary and flushes `call-log.json`.
- Accounts tab surfaces a stale-sync banner when an owned account's `lastSyncedAt` exceeds `max(2 × interval, 48h)` (hidden when schedule is `off`).
- **Entitlements:** Both the app and extension bundle IDs carry FinanceKit and the App Group; App Store Connect rejects extensions without FinanceKit (`ITMS-91154`).
