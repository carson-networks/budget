# Documentation

Architecture and design decisions matching the current `master`/`main` state of `budget`, `budget-server`, and `budget-stack`.

| Document | Scope |
|---|---|
| [Sync architecture](sync-architecture.md) | Shared `SyncPlanner`/`Executor`, Plaid pull sync, single-flight locking, server scheduler, and web sync controls |
| [Settings](settings.md) | Scoped Postgres settings (`instance_settings`, `user_settings`), live reload, per-provider sync config, and web Settings UI |
| [FinanceKit sync](financekit-sync.md) | `FinanceKitService` contract, API key auth, server-owned mapping rules, token CAS/reconcile, 14-day take-over, and web UI |
| [FinanceKit iOS app](financekit-ios.md) | `OpenPersonalFinance` app, delivery extension, `OpenPersonalFinanceKit` boundaries, App Group storage, and background triggers |
| [iOS releases](ios-release.md) | TestFlight signing, CI workflow, and release process |
| [CSV import](csv-import/README.md) | Generic CSV importer: column mapping, optimal 1-to-1 + N-to-1 split matching, per-account cutoff diff review, `CSVImportService` + batch rollback, and web wizard |
| [Follow-ups](follow-ups.md) | Unscheduled follow-up work |

Codebase conventions live alongside their code: [spec/arch.md](../spec/arch.md) (web frontend) and [ios/best-practices.md](../ios/best-practices.md) (iOS Swift).
