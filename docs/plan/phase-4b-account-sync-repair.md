# Phase 4b: current app and server cleanup + accounts screen

[Overview](README.md) · [Working rules](working-rules.md) · [Sync contract](sync-contract.md) · Previous: [Phase 4](phase-4-accounts.md) · Next: [Phase 5](phase-5-transactions.md)

Read the working rules before starting any task here.

**Depends on:** `P4b-S1` needs `P4-S2` (already merged). `P4b-A1` needs `P3-A2` (already merged on `master`); `P4b-A2` needs `P4b-A1`; `P4b-A3` needs `P4b-A2` and `P4b-S1` released. Does not depend on `P4-W1`. See [Parallel work](README.md#parallel-work).

**Outcome:** Every structural change to the existing `budget-server` and `ios/` codebase lands before Phase 5 begins new transaction-sync development, and the iOS Accounts screen is built once directly on the simplified architecture:
- **Server (`budget-server`):** `financekit.proto` gains all remaining additive fields/RPCs up front (`AccountSyncState` with `needs_reconcile`, raw `AccountBalanceSnapshot`, stateless `ReconcileTransactions` for stray-orphan cleanup, `expected_sync_version`, `next_transaction_token`, and `ResetAccountSync`), and `financekit_account_links` stores `transaction_token`, `sync_version`, and `needs_reconcile`.
- **iOS (`budget/ios/`):** Accounts, balances, and Diagnostics inspect Wallet data via direct FinanceKit snapshot queries (`accounts()`, `currentBalance(forAccountID:)`, `transactions(accountID:)`) plus chunked transaction streaming; JSON fixture files, export/redaction, `ChangeSet` merging, `GRDB.swift`/SQLite, local `TokenStore`, `WakeProbe`/`WakeLog`, and pass-through `Sync` middleman wrappers/fakes are removed; `ScheduleStore` (`schedule.json`) keeps the sync frequency picker; `LoggingBudgetAPI` writes an endpoint `CallLog` (`call-log.json`) surfaced in `Diagnostics`; and the **Accounts** tab (add, link to existing, take over, stop syncing) is wired directly to `BudgetAPI` and `FinanceDataSource`.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [x] | P4b-S1 | Additive sync-state, raw balance, reconcile and `ResetAccountSync` contract | budget-server | Agent |
| [x] | P4b-A1 | Direct FinanceKit snapshot reads, Swift sample builders, slim Diagnostics | budget | Agent |
| [x] | P4b-A2 | Drop `GRDB`/SQLite/middlemen, add atomic JSON `ScheduleStore` and `CallLog` | budget | Agent |
| [x] | P4b-A3 | Repin Swift proto client, Accounts screen (add, take over, unlink), Diagnostics cursor status | budget | Agent |
| [x] | — | Exit check passed | — | Human |

## Tasks

### P4b-S1 Additive sync-state, raw balance, reconcile and `ResetAccountSync` contract

- Additive proto updates in `proto/financekit/v1/financekit.proto` (per the [sync contract](sync-contract.md); existing field numbers 1..7 on `PushChangesRequest` stay intact for `buf breaking`):
  - Add `AccountSyncState` (`financekit_account_id`, optional `transaction_token`, `sync_version`, `needs_reconcile`).
  - Add `BalanceEntry` (`amount` unsigned decimal string, `is_credit`, `as_of`), `AccountBalanceSnapshot` (`available`, `booked`), and `ReconcileTransactions` (`repeated string present_transaction_ids`).
  - On `LinkedAccount`: `repeated AccountSyncState sync_states = 5;`.
  - On `PushChangesRequest`: `optional int64 expected_sync_version = 8;`, `optional bytes next_transaction_token = 9;`, `optional AccountBalanceSnapshot balance_snapshot = 10;`, and `optional ReconcileTransactions reconcile = 11;`.
  - On `PushChangesResponse`: `int64 sync_version = 5;`.
  - Add `rpc ResetAccountSync(ResetAccountSyncRequest) returns (ResetAccountSyncResponse);` (`financekit_account_id` → `sync_version`).
  - Run `make proto-generate` and confirm `buf lint` and `buf breaking` pass.
- Migration `000011_add_financekit_sync_state.{up,down}.sql`:
  - Add `transaction_token BYTEA`, `sync_version BIGINT NOT NULL DEFAULT 0`, and `needs_reconcile BOOLEAN NOT NULL DEFAULT FALSE` to `financekit_account_links`, and drop the unused `resync_started_at` column. Down migration restores `resync_started_at TIMESTAMPTZ` and drops the three added columns.
  - Run `make migrate` and `make generate`.
- Storage in `internal/storage/financekit/`:
  - Update `AccountLink` and `Reader` mapping with `TransactionToken []byte`, `SyncVersion int64`, and `NeedsReconcile bool` (removing `ResyncStartedAt` if present).
  - Add `FindAccountLinkForUpdate(ctx, financeKitAccountID)` (`SELECT ... FOR UPDATE`) and `ResetAccountSyncState(ctx, financeKitAccountID)` (sets `transaction_token = NULL`, sets `needs_reconcile = TRUE`, increments `sync_version`, returns the new `sync_version`) to `Writer`. `AdvanceAccountSyncState` is added in `P5-S1` alongside its `PushChanges` caller.
  - Run `make generate-mocks`.
- Action `internal/operator/actions/financekit_reset_account_sync.go` with tests: locks the link row via `FindAccountLinkForUpdate`, validates ownership (`ErrFinanceKitLinkNotFound` → `NotFound`, `AccountOwnedByAnotherKeyError` → `FailedPrecondition`), and calls `ResetAccountSyncState`.
- Handlers in `internal/connecthandlers/v1/financekit/`:
  - `ListAccounts`: populate `sync_states` only for links owned by the calling key (`link.APIKeyID == callerKeyID` and key not revoked); never leak another key's tokens.
  - `ResetAccountSync`: validate UUID, run the action, map errors per the contract, and return `sync_version`.
  - `PushChanges` remains `Unimplemented` until `P5-S1`.

Acceptance: `buf lint` and `buf breaking` pass; migration applies and rolls back cleanly; action and handler tests cover `ListAccounts` caller-scoped `sync_states` and `ResetAccountSync` (success setting `needs_reconcile = true` and clearing `transaction_token`, unknown link, other-key link, unauthenticated); `make format` and `go test ./...` pass; exercised against `make start-local` in `budget-stack`.

### P4b-A1 Direct FinanceKit snapshot reads, Swift sample builders, slim Diagnostics

**Depends on:** `P3-A2` (already merged on `master`). Can start immediately in parallel with `P4b-S1` and `P4-W1`.

- Replace history-drain reads on `FinanceDataSource` (`Domain`) and `FinanceKitDataSource` (`FinanceKitSource`):
  - Add direct snapshot queries: `accounts() async throws -> [WalletAccount]`, `currentBalance(forAccountID: UUID) async throws -> WalletBalance?` (via `FinanceStore.shared.accountBalances(query: AccountBalanceQuery())`, picking the latest `asOfDate` for `accountID`), and `transactions(accountID: UUID) async throws -> [WalletTransaction]` (via `FinanceStore.shared.transactions(query:)` filtered to `accountID`, sorted newest first).
  - Replace `transactionChanges(accountID:since:)` with chunked streaming: `transactionChangeChunks(accountID: UUID, since: Data?) -> AsyncThrowingStream<WalletTransactionChunk, any Error>` yielding one `WalletTransactionChunk` (`inserted: [WalletTransaction]`, `updated: [WalletTransaction]`, `deleted: [UUID]`, `newToken: Data`) per `FinanceStore.Changes<Transaction>` chunk straight through with no lookahead or `ChangeSet` merging.
  - Remove `accountChanges(since:)`, `balanceChanges(accountID:since:)`, `ChangeSet.swift`, `WalletChanges.swift`, `AccountHistoryRead.swift`, `WalletRead.swift`, `WalletHistoryReading.swift`, `WalletHistoryReader.swift`, `FakeWalletHistoryReader.swift`, `ChangeSetTests.swift`, and `WalletHistoryReaderTests.swift`.
- Replace JSON fixtures and export/redaction plumbing with Swift sample builders:
  - Delete `Domain/Wallet/WalletFixture.swift`, `WalletFixture+Redaction.swift`, `WalletFixtureRedactionTests.swift`, all `Storage/FixtureFile/*` files and `FixtureFileReaderTests.swift`, all `Features/Diagnostics/Export/*` files, `DiagnosticsExportSection.swift`, `DiagnosticsTokensSection.swift`, `Fakes/Fixtures/*`, `FixtureFiles.swift`, and `PhoneFixtureTests.swift`.
  - Remove `"Storage"` and `resources: [.copy("Fixtures")]` from `Fakes` in `OpenPersonalFinanceKit/Package.swift`.
  - Implement `FakeFinanceDataSource` (`accounts()`, `currentBalance(forAccountID:)`, `transactions(accountID:)`, and multi-chunk `transactionChangeChunks(accountID:since:)`) using pure Swift sample builders in `Fakes`, covered in `FakesTests`.
- Update `WakeProbe` (until `P4b-A2` removes it) to read `source.accounts()`.
- Slim the `Diagnostics` tab (`DiagnosticsModel`, `DiagnosticsView`, `DiagnosticsTransactionsView`, keeping the `TabView` layout):
  - Shows `WalletAuthorization` status, each shared Wallet account (name, short UUID, kind, `creditLimit`, current `booked` and `available` balances with `.privacySensitive()`), and a tap-through list of live raw `WalletTransaction`s (`source.transactions(accountID:)` with status badge, debit/credit, amount, merchant/description, and date, marked `.privacySensitive()`).

Acceptance: `make -C ios format`, `make -C ios lint`, and `make -C ios test` pass with zero warnings; `Fakes` has no `"Storage"` dependency or bundled JSON fixtures; Simulator run shows sample Wallet accounts, balances, and raw transactions in `Diagnostics`.

### P4b-A2 Drop `GRDB`/SQLite/middlemen, add atomic JSON `ScheduleStore` and `CallLog`

**Depends on:** `P4b-A1`. (No server release dependency.)

- Remove SQLite, `GRDB.swift`, local tokens, and phase-1 wake probing:
  - Delete `Domain/TokenStoring.swift`, `Domain/AccountTokens.swift`, `Fakes/InMemoryTokenStore.swift`, `Storage/TokenStore.swift`, `Storage/StorageDatabase.swift`, `Storage/ExpiringActivity.swift`, `StorageTests/TokenStoreTests.swift`, `Domain/WakeLogEntry.swift`, `Storage/WakeLog.swift`, `StorageTests/WakeLogTests.swift`, `Sync/WakeProbe.swift`, `SyncTests/WakeProbeTests.swift`, `Live/BackgroundWakes.swift`, `Features/Diagnostics/WakeLogModel.swift`, `FeaturesTests/WakeLogModelTests.swift`, and `OpenPersonalFinance/Features/Diagnostics/WakeLogView.swift`.
  - Keep `WakeCoordinator` in `Sync` (for `P7-A1`); `OpenPersonalFinanceDelivery` and `BackgroundRefresh` become clean no-ops until `P7-A1` and `P7-A2` wire `SyncEngine`.
  - Remove `GRDB.swift` from `ios/OpenPersonalFinanceKit/Package.swift` and refresh `Package.resolved` files.
- Keep the sync frequency picker backed by atomic JSON (`ScheduleStore`):
  - Replace SQLite in `ScheduleStore` with `schedule.json` in `AppGroupDirectory`, written with `[.atomic, .completeFileProtectionUntilFirstUserAuthentication]` using a private `Codable` file struct. Update `ScheduleStoreTests`.
- Add the phone-side endpoint `CallLog` and `LoggingBudgetAPI`:
  - Add `APICallEntry` (`id`, `date`, `method`, `durationMs`, `outcome`, `summary`—counts/codes only, never API keys, amounts, or merchant names) and `CallLogStoring` in `Domain`, `InMemoryCallLogStore` in `Fakes`, and `CallLog` (`call-log.json` in `AppGroupDirectory`, capped at 200 newest entries, coordinated synchronously via `NSFileCoordinator` with `FileProtectionType.completeUntilFirstUserAuthentication`) in `Storage`, with `CallLogTests` in `StorageTests`.
  - Add `LoggingBudgetAPI` (`Sync`) conforming to `BudgetAPI` that wraps `ConnectBudgetAPI` in `Dependencies.live(...)` and appends an `APICallEntry` for every `FinanceKitService` call (including `.unreachable` and `.unauthenticated` failures).
  - Show recent endpoint calls in a **Server Call Log** section/screen on the `Diagnostics` tab via `DiagnosticsModel`.
- Flatten pass-through middleman protocols, wrappers, duplicate error enums, and duplicate fakes:
  - Delete `ServerConnecting`, `ConnectionTestResult`, `ServerConnection`, `FakeServerConnection`, `ServerConnectionTests`; `ActivityReading`, `ActivityReader`, `FakeActivityReader`, `ActivityReaderTests`; and `SyncScheduling`, `SyncSchedule`, `FakeSyncSchedule`, `SyncScheduleTests`.
  - Remove `"Storage"` from `Sync`'s dependencies in `Package.swift` (so `Sync` depends only on `Domain`).
  - Update `ios/ast-grep/rules/`: remove `no-network-in-screen-models.yml` and `no-storage-in-screen-models.yml`, and add `no-storage-import.yml` (forbidding `import Storage` outside `Live` and `StorageTests`), keeping `no-network-import.yml`, `no-financekit-import.yml`, and `no-codable-domain-values.yml`.
  - Wire `Features` models (`SettingsModel`, `SyncFrequencyModel`, `DiagnosticsModel`) directly to `Domain` port protocols (`BudgetAPI`, `FinanceDataSource`, `BackgroundDeliveryControl`, `SettingsStoring`, `ScheduleStoring`, `CallLogStoring`), tested in `FeaturesTests` directly against `FakeBudgetAPI`, `FakeFinanceDataSource`, `FakeBackgroundDelivery`, and `InMemory*Store`.

Acceptance: no `GRDB` reference remains anywhere; `Sync` and `Fakes` do not depend on `Storage`; `Storage` holds only `AppGroupDirectory`, `SettingsStore`, `ScheduleStore`, and `CallLog`; `make -C ios format`, `make -C ios lint`, and `make -C ios test` pass with zero warnings; Simulator run against `make start-local` tests/saves settings, saves frequency, and records live `BudgetAPI` calls in Diagnostics' Server Call Log with zero `.sqlite` files created.

### P4b-A3 Repin Swift proto client, Accounts screen (add, take over, unlink), Diagnostics cursor status

**Depends on:** `P4b-A2` and `P4b-S1` released.

- Repin `ios/buf.gen.yaml` to the `budget-server` release tag containing `P4b-S1`, run `make -C ios proto-generate`, and commit the generated files.
- `Domain`, `BudgetClient`, and `Fakes`:
  - Add `BudgetAccount` (including `syncStates: [AccountSyncState]` with `financeKitAccountID`, `transactionToken`, `syncVersion`, `needsReconcile`), `BudgetAccountType`, `BudgetAccountSubType`, `AccountLink`, and `BudgetAPIError.failedPrecondition` in `Domain`.
  - Add `listAccounts`, `linkAccount`, and `unlinkAccount` to `BudgetAPI`, `ConnectBudgetAPI`, `LoggingBudgetAPI`, and `FakeBudgetAPI` (leaving `pushChanges` and `resetAccountSync` to `P5-A1`), with `BudgetClientTests` covering request bodies and `sync_states` decoding.
- Accounts tab (`AccountsView`, `AccountRowView`, `AddAccountSheet`, `AccountsModel` in `Features`, and pure `AccountJoin` in `Domain`), wired directly to `FinanceDataSource`, `BudgetAPI`, and `SettingsStoring` (no middleman wrapper):
  - Rows are the union of `source.accounts()` and `BudgetAPI.listAccounts(...)`, joined on FinanceKit account ID, each in one of four states: **Not Added**, **Syncing** (linked and owned by this phone), **Synced by <key name>** (owned by another key), **Removed from Wallet** (linked here but no longer shared by FinanceKit). Deleting an account on the server cascades its link and returns the Wallet row to **Not Added**.
  - **Add to Budget** on a "Not Added" row: a sheet with a name field that starts empty and shows `displayName` as its placeholder (blank sends `displayName`); type and subtype come from the Wallet account (per the contract); calls `BudgetAPI.linkAccount` with `new_account`. When the server has an unowned FinanceKit account of the same type, offers **Link to Existing** (`existing_account_id` + `take_over`).
  - **Take Over** on a "Synced by" row, behind a confirmation explaining the other phone will stop syncing it.
  - **Stop Syncing** (swipe action): calls `BudgetAPI.unlinkAccount`; explains the account and its transactions stay in budget and can be deleted from the web app.
- Settings shows the key name from `BudgetAPI.getStatus` (`ServerStatus`) directly in `SettingsModel` (after initial load so an unreachable server never holds launch).
- Update `DiagnosticsModel` and `DiagnosticsView` to display each linked account's server sync cursor summary (`syncVersion`, whether `transactionToken` is set, and `needsReconcile`) from `BudgetAPI.listAccounts`.

Acceptance: `DomainTests` for `AccountJoin` covering all four row states and take-over candidates; `BudgetClientTests` covering account RPCs and `sync_states` decoding; `AccountsModelTests`, `SettingsModelTests`, and `DiagnosticsModelTests` against `FakeBudgetAPI`, `FakeFinanceDataSource`, and `InMemorySettingsStore`; `make -C ios format`, `make -C ios lint`, and `make -C ios test` pass with zero warnings; Simulator run against `make start-local` adds sample accounts to `budget-server`, shows them in the web app, displays server cursor state, and logs the RPC calls in Diagnostics' Server Call Log.

## Exit check

- Deploy `budget-server` with `P4b-S1` and confirm migration `000011` applies cleanly.
- Install the TestFlight build with `P4b-A3` on physical phones.
- Confirm the 3 tabs (`Accounts`, `Diagnostics`, `Settings`) work end to end:
  - Adding a Wallet account in `Accounts` creates it in `budget-server` and it appears in the web UI's account list; deleting it in the web UI returns it to **Not Added**.
  - A second phone, with its own key, shows that account as **Synced by <first phone>** and can take it over.
  - Manual and Plaid accounts do **not** appear in the app.
  - `Diagnostics` shows live Wallet accounts, Apple Card `creditLimit`, matching current balances, recent raw transactions, server sync cursor state (`syncVersion = 0`, no token yet), and recent `FinanceKitService` calls in **Server Call Log**—with no SQLite files created.
  - `Settings` displays the key name, tests/saves credentials, and preserves the sync frequency picker.
