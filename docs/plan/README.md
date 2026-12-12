# FinanceKit sync: plan

Status: in progress

## Goal

Get Apple Card, Apple Cash and Apple Savings accounts, transactions, balances and credit limits into budget-server. FinanceKit is on-device only, so an iOS app reads Wallet data on the phone and pushes it to budget-server over ConnectRPC. The app and its background delivery extension both have the FinanceKit entitlement (decision 16).

```
┌──────────────── iPhone ────────────────┐         ┌────────── home server ──────────┐
│ Wallet ─► FinanceKit                   │         │ Traefik ─► edge (Caddy) /api     │
│                                        │  HTTPS  │              │                   │
│  OpenPersonalFinance app ──────────────┼────────►│        budget-server             │
│  OpenPersonalFinanceDelivery extension │ Connect │        FinanceKitService         │
│  (Keychain + schedule.json + call-log) │ Bearer  │              │                   │
└────────────────────────────────────────┘         │           Postgres               │
                                                   │   (links + history tokens)       │
                                                   └──────────────────────────────────┘
```

Data only flows phone → server. FinanceKit background delivery, `BGAppRefreshTask`, and foreground opens trigger syncs.

## How it works for the user

1. In the web UI's API keys settings, create an API key for the phone (one named key per phone, for example `"Carson's iPhone"`).
2. In the app, enter the **endpoint URL** (for example `https://budget.prod.carsonnetworks.net/api`) and paste the key. **Test Connection** confirms both.
3. Grant FinanceKit access and pick which Wallet accounts to share.
4. For each Wallet account, tap **Add to Budget**. This is the only way a FinanceKit account is created. The web UI's Add account menu only shows a call-out pointing at the app.
5. Pick a sync frequency (hourly, daily, weekly, or manual only). From then on the app syncs in the background, on open, and from a **Sync Now** button.

## Components

| Piece | Repo | Role |
|---|---|---|
| `OpenPersonalFinance` app, `OpenPersonalFinanceDelivery` extension, `OpenPersonalFinanceKit` package | `budget`, under `ios/` | Reads FinanceKit, pushes raw Wallet facts, owns endpoint/key, local schedule, and endpoint call log |
| `FinanceKitService` | budget-server | New ConnectRPC service, bearer-key protected. New sync type with a no-op provider. Owns budget mapping rules, link tables, transaction history token + `sync_version`, pending flag, credit limit, last-synced |
| Web UI | `budget`, under `src/` | Call-out in Add account, "Apple Wallet" label, last-synced, pending badge, credit limit |
| Local stack, production compose | budget-stack, infra-prod | Local builds, version bumps |

## Design decisions

Numbered so tasks can refer to them.

1. **Dedicated RPCs, not the existing ones.** `FinanceKitService` has its own account and change RPCs, scoped to FinanceKit-type accounts.
2. **No-op sync provider.** Required: `Orchestrator.Sync` errors on any account whose sync type has no registered provider, which would break Plaid sync-all too.
3. **Last-synced time lives in budget-server**, updated by every write RPC, so the web UI can show it.
4. **Pending is shown.** budget-server stores a `pending` flag; the UI badges it. A pending charge is updated in place when it books.
5. **Rejected and deleted charges are removed automatically.** FinanceKit reports both, so the "vanished charge" gap in the LunchSync plan is gone.
6. **Fixed shapes first, behaviour second.** The core proto is defined in phase 3 and finalized additively in phase 4b (`AccountSyncState`, raw `AccountBalanceSnapshot`, `ReconcileTransactions`, and `ResetAccountSync`) before Phase 5 begins. The app's own Swift API is added in the task that first calls it.
7. **Bearer API key, created from the web UI**, shown once and stored hashed. One named key per phone. Only `FinanceKitService` checks it; the web RPCs stay as they are.
8. **Accounts are created only from the app.** There is no web or generic RPC path that produces a FinanceKit-type account.
9. **Link tables on the server, as Plaid does it.** `financekit_account_links` and `financekit_transaction_links` map FinanceKit UUIDs to budget IDs. Writes are upserts keyed on the FinanceKit ID, so a replayed batch changes nothing.
10. **Transaction history tokens live on `budget-server` (`financekit_account_links`) and advance atomically with `PushChanges`; there is no local outbox.** Accounts, balances, and Diagnostics use direct FinanceKit snapshot queries (`accounts(query:)`, `accountBalances(query:)`, `transactions(query:)`), while `FinanceStore` retains all unacknowledged transaction changes behind the server's saved `transaction_token`. `ListAccounts` returns the caller's `AccountSyncState` (`transaction_token`, `sync_version`, `needs_reconcile`), and each `PushChanges` call carries `expected_sync_version` plus an optional `next_transaction_token` to commit in the same Postgres transaction under `SELECT ... FOR UPDATE` (`Aborted` on conflict). Resyncing calls `ResetAccountSync` (`transaction_token = NULL`, `needs_reconcile = TRUE`, bump `sync_version`), replays chunks idempotently, and sends `ReconcileTransactions` on the trailing push to remove stray orphaned rows.
11. **One syncing phone per account, with 14-day cutover protection on take-over.** Phase 2 confirmed FinanceKit IDs differ across phones for shared accounts. Each link records which key owns it; a second or replacement phone can take it over (`P9-S1`), setting `sync_cutoff_date` (`last_synced_at - 14 days`) so pre-cutover history is untouched and overlap transactions re-key cleanly.
12. **Background sync is the FinanceKit background delivery extension** at a user-picked `hourly` / `daily` / `weekly` / `manual` schedule, with `BGAppRefreshTask` and sync-on-open (plus **Sync Now**) as backups. No APNs silent push or live monitoring.
13. **iOS 27 minimum, iPhone only, Swift 6.4 (Swift 6 language mode), SwiftUI, a committed Xcode 27 project.** The app is `OpenPersonalFinance`, bundle ID `net.carsonnetworks.OpenPersonalFinance`; the extension is `net.carsonnetworks.OpenPersonalFinance.Delivery`. It lives in `ios/` in the budget repo, with its own CI job. It shares the web app's `vX.Y.Z` release tags; the iOS release workflow runs on each tag but only builds when `ios/` changed since the previous one. No project generator: the `.xcodeproj` is committed in Xcode 27's project format (`project.xcproj`) and uses folder-synchronized groups.
14. **Credit limit only.** Due date, minimum payment and overdue amount are available from FinanceKit but left to phase 11.
15. **Minimal local state in the App Group, no SQLite or `GRDB.swift`.** Endpoint URL and API key live in the Keychain (`kSecAttrAccessibleAfterFirstUnlock` + App Group `kSecAttrAccessGroup`). Sync schedule (`schedule.json`), the `BudgetAPI` endpoint call log (`call-log.json`, recorded automatically by `LoggingBudgetAPI`), and Phase 9 pause state (`pause-state.json`) live in small atomic JSON files in the App Group container with `FileProtectionType.completeUntilFirstUserAuthentication`. Concurrent app and extension syncs coordinate on `budget-server` via Postgres row locks and `sync_version` CAS instead of a local `SyncLease`. Each store maps `Domain` values to private `Codable` file shapes inside `Storage`, so `Domain` values are never `Codable`.
16. **FinanceKit is granted per bundle ID.** The app and the extension each needed their own approval; both have it, and both App IDs carry FinanceKit and the App Group. App Store Connect rejects a build whose background delivery extension lacks FinanceKit (ITMS-91154), so the release workflow requires it on both profiles.
17. **CI runs on GitHub's `xcode-27` runner with Xcode 27.2 selected**, matching local development. The default `macos-26` runner's Xcode 26 cannot open the project. `xcode-27` is a public preview; move to the GA label when there is one.
18. **One canonical `Domain` model, strict adapter boundaries, and server-owned budget rules.** Generated Connect and protobuf code is internal to `BudgetClient`, and `FinanceKit` is imported only in `FinanceKitSource` (plus the extension entry point). `Domain` holds canonical Wallet and sync value types plus port protocols (`FinanceDataSource`, `BackgroundDeliveryControl`, `BudgetAPI`, `SettingsStoring`, `ScheduleStoring`, `CallLogStoring`, `SyncRunning`); `Features` models use those `Domain` ports directly without pass-through wrapper services, while `budget-server` owns budget accounting rules (transaction sign/name fallback, balance `booked`/`available` selection, and balance sign).

## FinanceKit facts this plan relies on

| Fact | API |
|---|---|
| Feature availability check (region / device eligibility) | `FinanceStore.isDataAvailable(.financialData)` |
| Direct snapshot reads for accounts, balances, and Diagnostics transactions | `accounts(query:)`, `accountBalances(query:)`, `transactions(query:)` |
| Incremental transaction reads with resumable tokens | `transactionHistory(forAccountID:since:isMonitoring:)` (tracked per linked account on `budget-server` in `financekit_account_links`); `HistoryToken` is `Codable` |
| Each change set has inserted, updated and deleted items | `FinanceStore.Changes` |
| Transaction status values | `authorized`, `pending`, `booked`, `rejected`, `memo` |
| Credit data on liability accounts | `LiabilityAccount.creditInformation.creditLimit` (also `minimumNextPaymentAmount`, `nextPaymentDueDate`, `overduePaymentAmount`) |
| Balance | `AccountBalance.currentBalance` (`available`, `booked`, or both) |
| Background delivery | `enableBackgroundDelivery(for:frequency:)`, `BackgroundDataType` (`accounts`, `accountBalances`, `transactions`), `UpdateFrequency` (`hourly`, `daily`, `weekly`), `BackgroundDeliveryExtension.didReceiveData(for:)` / `willTerminate()`; extension point `com.apple.financekit.background-delivery` |
| The wake-up names only data types, not accounts or items | `didReceiveData(for:)` gets `[BackgroundDataType]`; the extension asks each linked account's history since its server-saved token |
| Entitlements are granted per bundle ID | The extension needs its own FinanceKit approval (decision 16) |
| A shipped background delivery extension must carry FinanceKit | Otherwise ITMS-91154 on upload (decision 16) |
| Extension needs an App Group shared with the app | "Implementing a background delivery extension" |
| No data in the Simulator | Everything is built behind `FinanceDataSource` with Swift sample builders in `Fakes` |

## Phases

Phases are numbered in the order they are checked, not the order work must start: the app, server and web tracks run in parallel (see [Parallel work](#parallel-work)). A phase's exit check needs every earlier phase it depends on to have passed. Each phase ends with a release and deploy, which is implied and not listed as a task.

| Done | # | Phase | Outcome |
|---|---|---|---|
| [x] | 0 | [Setup](phase-0-setup.md) | An empty app builds, tests and reaches TestFlight from CI; the stack runs local builds |
| [x] | 1 | [FinanceKit read side](phase-1-financekit-read.md) | The app reads Wallet data behind a protocol and shows it on a diagnostics screen; nothing is sent |
| [x] | 2 | [Phone test](phase-2-phone-test.md) | Device-only questions answered on real phones; contract corrected. Go/no-go on shared accounts |
| [x] | 3 | [Server endpoints, wired to the app](phase-3-server-endpoints.md) | `FinanceKitService` and every new field exist, unimplemented; the app has a generated client and an endpoint setting |
| [x] | 4 | [Accounts and auth](phase-4-accounts.md) | API key auth, web key management, and server account RPCs work end to end |
| [x] | 4b | [Current app and server cleanup + accounts screen](phase-4b-account-sync-repair.md) | Finalize additive proto & server sync state; switch iOS to snapshot reads, Swift fakes, slimmed Diagnostics + `CallLog`, atomic JSON `ScheduleStore`, no `GRDB` or middleman wrappers; build the Accounts tab |
| [x] | 5 | [Transactions](phase-5-transactions.md) | A sync inserts transactions correctly; a second sync adds nothing |
| [x] | 6 | [After the first insert](phase-6-after-first-insert.md) | Pending, updates, deletes, server-mapped balances, credit limit, last-synced, stateless orphan reconcile |
| [x] | 7 | [Background sync](phase-7-background-sync.md) | Syncs on the chosen interval with the app closed |
| [x] | 8 | [Web UI](phase-8-web-ui.md) | Call-out, label, last-synced, pending badge, credit limit |
| [x] | 8b | [SyncPlanner](phase-8b-sync-planner.md) | Pure, provider-agnostic `SyncPlanner` in `budget-server`; `FinanceKitSync` wired to it |
| [ ] | 9 | [Hardening](phase-9-hardening.md) | Safe `sync_cutoff_date` take-over and a week of unattended sync on every phone, with alerting |
| [ ] | 11 | [Follow-ups](phase-11-follow-ups.md) | Unscheduled |

Until phase 8 step 2 is deployed, FinanceKit accounts show as "Manual" in the web UI.

## Parallel work

Three tracks can run at the same time. An arrow means "needs this first".

```mermaid
flowchart TD
  subgraph App["iOS app"]
    P0[Phase 0 setup] --> P1[Phase 1 read side] --> P2[Phase 2 phone test]
    P1 --> A3[Phase 3 app: client, settings] --> A4b[Phase 4b app: snapshot reads, drop GRDB & middlemen, CallLog, accounts screen]
    A4b --> A5[Phase 5 app: sync engine] --> A6[Phase 6 app: balances, resync]
    A5 --> P7[Phase 7 background sync]
  end
  subgraph Server["budget-server"]
    S3[Phase 3 server: proto] --> S4[Phase 4 server: keys, links] --> S4b[Phase 4b server: final additive proto, sync state] --> S5[Phase 5 server: inserts] --> S6[Phase 6 server: updates, balances, reconcile] --> S8b[Phase 8b server: SyncPlanner]
  end
  subgraph Web["Web UI"]
    W1[Phase 8 step 1: regenerate] --> W2[Phase 8 step 2: label, call-out] --> W3[Phase 8 step 3: badges, limit]
  end
  S3 --> A3
  S3 --> W1
  S4 --> W2
  S4b --> A4b
  S6 --> W3
  S4b -. exit check .-> A4b
  S5 -. exit check .-> A5
  S6 -. exit check .-> A6
  P2 -. corrections .-> S3
  A6 & P7 & W3 & S8b --> P9[Phase 9 hardening]
```

- **Phase 4b cleans up existing app and server code before Phase 5 starts:** `P4b-A1` and `P4b-A2` run without waiting on a server release; only `P4b-A3` needs the `P4b-S1` release tag to regenerate `BudgetClient`. No later phase touches `.proto` or repins `ios/buf.gen.yaml`.
- **The server chain needs no app.** Phases 4b to 6 on the server can be built and tested by calling the RPCs directly.
- **App phases 5 and 6 are built against fakes.** They need the matching server phase only to pass their exit checks (dashed arrows).
- **Phase 7 needs app phase 5, not phase 6.** Phase 8 needs only the server.
- **Within one repo area, tasks go one at a time:** the server chain shares migration numbers and the app tasks share one package. Human tasks and exit checks are the real bottleneck.

Each phase file opens with a progress table listing its tasks and a **Depends on** line. Rows are ticked as tasks are confirmed done (see the working rules), and the phase is ticked here when its exit check has passed.

Supporting files:

- [Working rules](working-rules.md): what the implementing agent must follow in every task.
- [Sync contract](sync-contract.md): mapping rules, the proto, the tables, and the phone-test results.

## Risks

| Risk | Mitigation |
|---|---|
| Phone can't reach the server away from home | Sync is retried on every trigger; unacknowledged changes stay in `FinanceStore` behind the server-saved history token and are re-read on the next run. On-demand VPN is a human setup step in phase 2. |
| Background delivery fires less often than its frequency suggests | `BGAppRefreshTask` and sync-on-open as backups; the stale warning in the app and web UI shows when it stops. |
| FinanceKit reads fail while the phone is locked | Treated as "retry later", not an error. |
| Shared accounts have different IDs on each phone | One owner per account, with `sync_cutoff_date` 14-day overlap re-key on take-over (`P9-S1`). |
| User revokes FinanceKit access or removes an account from sharing | The app shows the account as disconnected; the server keeps the data. |
| Version coupling between app and server | Additive proto changes finish in phase 4b; the app pins a budget-server proto tag; deploy the server first. |
| TestFlight builds expire after 90 days | Calendar reminder; merge an iOS change or dispatch the iOS release workflow. |
| macOS CI minutes | The iOS job only runs when `ios/**` changes. |
| The `xcode-27` runner is a preview and may queue or break | Rerun; switch to the GA label once GitHub publishes it. |
