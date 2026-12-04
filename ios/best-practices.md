# iOS best practices

How Swift code in `ios/` is structured and written. Process rules (branches, PRs, checks, task order) live in [docs/plan/working-rules.md](../docs/plan/working-rules.md); where the two overlap, they agree.

## Layout

```
ios/
  OpenPersonalFinance/                 app target: SwiftUI views and composition only
    OpenPersonalFinanceApp.swift       @main; builds Dependencies and the root models, injects them
    Features/<Feature>/                one folder per tab or flow: Onboarding, Accounts, Diagnostics, Settings
    Components/                        small reusable views (MoneyText, StatusBadge)
    Assets.xcassets
  OpenPersonalFinanceDelivery/
    OpenPersonalFinanceDelivery.swift  entry point only: build Dependencies, run the engine, cancel and await shutdown on willTerminate
  OpenPersonalFinanceKit/
    Package.swift
    Sources/<Target>/
    Tests/<Target>Tests/
```

Group by feature, not by kind. There are no top-level `Views/`, `ViewModels/` or `Models/` folders. The project uses folder-synchronized groups, so the folder on disk is the group in Xcode and adding a file never touches the project.

## Package targets

Each rule in the working rules about who may import what is a target boundary, so the compiler rejects an import of a package module the target does not depend on.

| Target | Holds | Depends on |
|---|---|---|
| `Domain` | Canonical value types (`WalletAccount`, `WalletBalance`, `WalletTransaction`, `WalletTransactionChunk`, `BudgetAccount`, `AccountSyncState`, `AccountLink`, `APICallEntry`, `SyncTrigger`, `SyncFrequency`, `ServerSettings`, `ServerStatus`, `AppVersion`), domain edge errors (`FinanceDataError`, `BudgetAPIError`), port protocols (`FinanceDataSource`, `BackgroundDeliveryControl`, `BudgetAPI`, `SettingsStoring`, `ScheduleStoring`, `CallLogStoring`, `SyncRunning`), and pure functions (`AccountJoin`, URL validation, schedule and throttle calculations). Foundation only. | nothing |
| `FinanceKitSource` | `FinanceKitDataSource` (direct snapshot queries `accounts()`, `currentBalance(forAccountID:)`, `transactions(accountID:)`, plus chunked `transactionChangeChunks(accountID:since:)`) and `FinanceKitBackgroundDelivery`, with the FinanceKit → `Wallet*` mapping. The only target that imports FinanceKit. | `Domain` |
| `BudgetClient` | `ConnectBudgetAPI`, direct `Domain` values ↔ generated message conversion, and internal `Gen/`. The only target that imports Connect or SwiftProtobuf. | `Domain`, `connect-swift`, `swift-protobuf` |
| `Storage` | `AppGroupDirectory`, `SettingsStore` (Keychain), and atomic JSON stores in the App Group (`ScheduleStore` `schedule.json`, `CallLog` `call-log.json`, and Phase 9 pause state). Conforms to `Domain` `*Storing` protocols. (No SQLite or `GRDB.swift` after `P4b-A2`.) | `Domain` |
| `Sync` | `SyncEngine` actor, `WakeCoordinator`, and `LoggingBudgetAPI` decorator (records every `BudgetAPI` call in `CallLogStoring`). Reaches FinanceKit, storage, and the server only through `Domain` port protocols. | `Domain` |
| `Live` | `Dependencies` and `Dependencies.live(...)`: the one place real implementations are wired together (`LoggingBudgetAPI` wrapping `ConnectBudgetAPI`, stores, `SyncEngine`). | `Domain`, `Sync`, `Storage`, `FinanceKitSource`, `BudgetClient` |
| `Features` | `@Observable` screen models (`OnboardingModel`, `AccountsModel`, `AccountDetailModel`, `DiagnosticsModel`, `SettingsModel`, `SyncFrequencyModel`, `SyncStatusModel`). `MainActor` by default. Depends directly on `Domain` port protocols (never concrete `Storage`, `BudgetClient`, or `FinanceKitSource`), keeping screen-model tests fully in-memory via `Fakes`. | `Domain` |
| `Fakes` | `FakeFinanceDataSource` (with pure Swift sample builders), `FakeBackgroundDelivery`, `FakeBudgetAPI`, `FakeSyncRunner`, and in-memory `InMemory*Store` fakes for `Domain` port protocols. Used by both `SyncTests`, `FeaturesTests`, previews, and the Simulator. | `Domain` |

```
App target  ──► Features, Live, Fakes
Extension   ──► Live
Features    ──► Domain
Sync        ──► Domain
Storage     ──► Domain
Fakes       ──► Domain
Live        ──► Sync, Storage, FinanceKitSource, BudgetClient ──► Domain
```

- Dependencies only point down this graph. Nothing depends on `Live` except the two entry points, and neither `Sync`, `Features`, nor `Fakes` depends on `Storage`, `BudgetClient`, or `FinanceKitSource`.
- The extension never links `Features` or SwiftUI.
- Apple frameworks can be imported from any target, so the FinanceKit rule is also checked by `make lint`. The exceptions are `FinanceKitSourceTests`, and the extension entry point, which imports FinanceKit only for `BackgroundDeliveryExtension` and `FinanceStore.BackgroundDataType`; its body calls `Live` and nothing else.
- Generated protobuf and Connect code is generated with `Visibility=Internal`, so wire types cannot leave `BudgetClient`.
- Use `package` access for what targets share inside the package and `public` only for what the app or extension calls.
- Each test target depends on the target under test and `Fakes`, nothing else.

## Concurrency

- Swift 6.4 (`// swift-tools-version: 6.4` in `Package.swift`, Swift 6 language mode with strict concurrency). Every target enables the `NonisolatedNonsendingByDefault`, `InferIsolatedConformances` and `MemberImportVisibility` upcoming features (matching the Xcode targets). `Features` and the app target set default actor isolation to `MainActor`; the extension and all other package targets stay explicitly `nonisolated`.
- Shared mutable state lives in an `actor` (`SyncEngine`, `WakeCoordinator`, stores). No `NSLock`, `os_unfair_lock`, `DispatchQueue` or `@unchecked Sendable` to silence the compiler; `Synchronization.Mutex` is acceptable for tiny synchronous state if needed.
- Mark CPU-heavy functions that must leave the caller's actor `@concurrent`. Do not use `Task.detached` for that.
- Long work checks `Task.isCancelled` at each batch boundary, and cancellation leaves server-committed tokens consistent. Do not leave throwing `Task` values unhandled (Swift 6.4 warns on unused throwing tasks): store the handle or catch inside the task.
- No Combine in new code. Use `async`/`await`, `AsyncStream`, and `Observations` to observe `@Observable` state outside SwiftUI.

## Composition and dependency injection

- The entry points are the composition roots. `OpenPersonalFinanceApp` calls `Dependencies.live(...)`—selecting `FakeFinanceDataSource` only under `#if DEBUG || targetEnvironment(simulator)` so Release builds on a device always use FinanceKit—then builds the long-lived screen models once in `@State` and injects them with `.environment(_:)`. The extension calls `Dependencies.live()`, serializes overlapping `didReceiveData(for:)` calls via `WakeCoordinator`, and in `willTerminate()` cancels active work and awaits graceful drain (bounded by a short timeout) before returning so `LoggingBudgetAPI` call-log writes finish cleanly.
- The app target also owns system registrations that need an app: `.backgroundTask(.appRefresh(...))` (scheduling with `try await BGTaskScheduler.shared.submitTaskRequest(_:)`; `submit(_:)` is deprecated in iOS 27) and scene phase. Each handler is a one-line call into package code.
- Below the roots, dependencies arrive through `init` parameters typed as `Domain` port protocols (`any FinanceDataSource`, `any BudgetAPI`, `any SettingsStoring`, `any ScheduleStoring`, `any CallLogStoring`, `any SyncRunning`). Do not add pass-through wrapper services or duplicate error enums between `Features` and `Domain` ports.
- No singletons, `static let shared`, service locators or DI frameworks.

## Views and screen models

- Keep the 3-tab `TabView` structure (`Accounts`, `Diagnostics`, `Settings`, plus `Onboarding` before setup), using the `Tab` builder (not `.tabItem`), with a separate `NavigationStack` and value-based `navigationDestination(for:)` inside each tab—never wrap a `TabView` in a `NavigationStack`.
- A screen model is an `@Observable final class` in `Features`. It owns the screen's state and every action: loading, validation, formatting decisions, error mapping. Its properties are `public private(set)`; the view changes state only through methods.
- Long-lived models are owned in `@State` by the composition root and read with `@Environment(AccountsModel.self)`. State that belongs to one view (a text field, a sheet flag) is `@State private var`. A child given a model by its parent takes it as a plain property, or `@Bindable` when it needs bindings.
- Views only lay out and bind. Closures in `Button`, `.task` and `.onChange` are one-line calls into the model.
- Load with `.task { await model.load() }`, never `onAppear`, so loading is cancelled when the view goes away.
- Split a view when its file passes ~150 lines or its `body` branches on anything beyond display. Extract subviews as structs, not `@ViewBuilder` helper functions.
- Every view file has a `#Preview` built from `Fakes`.
- Prefer standard SwiftUI system controls and Liquid Glass materials over custom chrome, and `FormatStyle` (`Decimal.formatted`, `Date.formatted`) over `NumberFormatter`/`DateFormatter`.
- **iOS 27 layout and chrome:** iOS 27 removes fixed-size compatibility modes for iPhone apps (iPhone Mirroring, iPad multitasking), so avoid fixed-width layout assumptions and adapt cleanly via `horizontalSizeClass`. Use `.appearsActive` to tone down custom status indicators when inactive, toolbar `.visibilityPriority(...)` where space is tight, and `swipeActionsContainer` if any ledger screen moves from `List` to a custom `ScrollView`/`LazyVStack`.
- **Title case for user-facing text:** navigation and screen titles, tab names, section headers, buttons, menu items, labels and picker options. Capitalize every word except articles, coordinating conjunctions and short prepositions, unless one comes first or last: "Try Again", "Wallet Access Off", "Server Call Log". Text written as full sentences (descriptions, messages, alert bodies) stays in sentence style.
- **Privacy in the UI:** Apply `.privacySensitive()` to balances, credit limits, and transaction rows so App Switcher snapshots (and any future widgets) redact financial data.
- No `ObservableObject`, `@Published`, `@StateObject`, `AnyView`, or `GeometryReader` as a layout workaround.

## Storage and network boundaries

`Package.swift` and `make lint` enforce these.

- **One canonical `Domain` model, never `Codable`.** `Domain` values use true Swift primitives (`Decimal`, `UUID`, `Date`, `URL`) and never conform to `Codable`. Each local JSON file in `Storage` gets a private `Codable` file struct mapped to and from the `Domain` value, and `BudgetClient` maps `Domain` values directly to and from internal generated protobuf messages.
- **No concrete `Storage`, `BudgetClient`, or `FinanceKit` imports in `Features`, `Sync`, `Domain`, or the app target.** Screen models and `SyncEngine` talk strictly to `Domain` port protocols (`BudgetAPI`, `FinanceDataSource`, `SettingsStoring`, `ScheduleStoring`, `CallLogStoring`, `SyncRunning`).
- **Generated code stays internal to `BudgetClient`.** Only `BudgetClient` imports Connect and SwiftProtobuf.

## Mapping

Data crosses only the two adapter boundaries—there is no intermediate "server-flavored domain model" inside `Domain`, and `budget-server` owns budget accounting rules (sign conventions, name fallback, pending/review transitions, and `booked`/`available` balance selection):

| Step | Target |
|---|---|
| `FinanceKit` types → `Domain` `Wallet*` values (dropping `.memo` transactions) | `FinanceKitSource` |
| Private `Codable` file structs ↔ `Domain` values (`schedule.json`, `call-log.json`, `pause-state.json`) | `Storage` |
| `Domain` values (`WalletTransaction`, `WalletBalance`, `BudgetAccount`, `AccountLink`) ↔ internal generated protobuf messages (including unsigned decimal strings and timestamps) | `BudgetClient` |

## Networking

- `BudgetAPI` takes and returns canonical `Domain` types. `ConnectBudgetAPI` converts directly to and from generated messages inside `BudgetClient`.
- Errors are mapped at that boundary into `BudgetAPIError` (`.unauthenticated`, `.notFound`, `.failedPrecondition`, `.aborted`, `.invalidArgument`, `.unimplemented`, `.unreachable`, `.other`). Nothing outside `BudgetClient` sees a `ConnectError`, and screen models do not duplicate `BudgetAPIError` into per-screen error copies.
- `LoggingBudgetAPI` (`Sync`) wraps `ConnectBudgetAPI` in `Live` and records every call's timestamp, RPC method, duration, outcome, and sanitized counts in `CallLogStoring`—never logging the API key, merchant names, or dollar amounts.
- The endpoint is `https`, except `localhost` in debug builds. The key goes in the `Authorization: Bearer` header and nowhere else.
- `BudgetClientTests` checks request bodies against captured JSON so wire drift shows up as a test failure.

## Storage

- Transaction history tokens (`transaction_token`), `sync_version`, and `needs_reconcile` live on `budget-server` (`financekit_account_links`) and advance atomically with `PushChanges` under Postgres row locks and `sync_version` CAS (`Aborted` on conflict), while accounts, balances, and Diagnostics transactions use direct FinanceKit snapshot queries (`P4b-A1`), so the app and extension do not maintain a local SQLite database or cross-process `SyncLease` (removed in `P4b-A2`).
- Small local App Group state (`ScheduleStore` `schedule.json`, `CallLog` `call-log.json`, and Phase 9 `pause-state.json`) lives in atomic JSON files under `AppGroupDirectory`, written with `[.atomic, .completeFileProtectionUntilFirstUserAuthentication]` inside a directory created with `FileProtectionType.completeUntilFirstUserAuthentication`. `CallLog`'s append-and-trim (cap 200) serializes synchronously under `NSFileCoordinator` (never held across `await`), recovers cleanly from corrupt files by logging a warning and starting fresh, and skips malformed entries with a warning.
- All paths come from one `AppGroupDirectory` value so tests point it at a temporary directory.
- The extension runs while the phone is locked. Keychain items use `kSecAttrAccessibleAfterFirstUnlock` (never the `WhenUnlocked` default, and intentionally not `ThisDeviceOnly` so encrypted device backups and phone upgrades carry the key over), and App Group files use `.completeUntilFirstUserAuthentication` (never `.completeFileProtection`). A "locked" failure from FinanceKit means retry later, not an error.
- The API key lives only in the Keychain, shared with the extension by passing the App Group identifier (`group.net.carsonnetworks.OpenPersonalFinance`) as `kSecAttrAccessGroup` (included automatically by iOS, so no separate `keychain-access-groups` entitlement or Team ID prefix is needed): never `UserDefaults`, files, logs or `CallLog`.

## Errors

- Only two domain edge error enums (`FinanceDataError` and `BudgetAPIError`), mapped once where external errors enter `FinanceKitSource` or `BudgetClient`.
- No `try!`, force unwraps, or `fatalError` for recoverable states (`swift-format` enforces the first two).

## Logging

- `os.Logger`, subsystem `net.carsonnetworks.OpenPersonalFinance`, one category per target, declared in that target's `Log.swift`.
- Interpolations state their privacy. Counts, IDs and states are `.public`; anything describing money or merchants is `.private` and does not belong at info level or in `CallLog`.

## Testing

- Swift Testing (`@Test`, `#expect`, `#require`), with parameterized tests for mapping tables.
- Hand-written fakes from `Fakes` built with pure Swift sample builders; no mocking libraries and no bundled JSON fixture files.
- Test `Domain` pure helpers, `Storage` file/Keychain stores, `Sync` (`SyncEngine`, `WakeCoordinator`, `LoggingBudgetAPI`), `BudgetClient` wire encoding/decoding, and `Features` models (directly against `FakeBudgetAPI`, `FakeFinanceDataSource`, and `InMemory*Store`). SwiftUI views are covered by previews and the Simulator, not unit tests.

## Files and style

- One primary type per file, named after it. Extensions that add a concern go in `Type+Concern.swift` (`WalletTransaction+Wire.swift`).
- `make format` and `make lint` must pass; `.swift-format` is the style source of truth.
- Zero warnings. The project sets `SWIFT_TREAT_WARNINGS_AS_ERRORS` and `GCC_TREAT_WARNINGS_AS_ERRORS`, every package target uses `.treatAllWarnings(as: .error)`, and the Makefile fails `build` and `test` on any remaining `warning:` line (linker, asset catalog, build system). The only allowlisted line is the App Intents metadata notice, which Xcode prints for every target that does not link AppIntents. `make lint` runs `ast-grep scan --error`, so warning-level rules fail too.
- Add API with its caller: a task adds only what its own code or the next task calls, conformances included (see the working rules).
- Comments are one-line "why" only.
- No third-party dependencies beyond `connect-swift` and `swift-protobuf` without asking (and `GRDB.swift` only until `P4b-A2` removes it).

## Not used here

The Composable Architecture, VIPER, coordinators, pass-through use-case wrapper classes, SwiftData, Core Data, and SQLite. The package targets, `Domain` port protocols, and `@Observable` models above already give the separation and testability those exist for.
