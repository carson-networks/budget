# Phase 8b: SyncPlanner

[Overview](README.md) · [Working rules](working-rules.md) · [Sync contract](sync-contract.md) · Previous: [Phase 8](phase-8-web-ui.md) · Next: [Phase 9](phase-9-hardening.md)

Read the working rules before starting any task here.

**Depends on:** Phase 6 server tasks. Can run before `P9-S1` so take-over logic lands cleanly in the planner. See [Parallel work](README.md#parallel-work).

**Outcome:** `budget-server` has a pure, provider-agnostic `SyncPlanner` that turns incoming sync data + existing DB state into a concrete list of operations, and `FinanceKitSync` executes that plan inside its transaction. No behavior change for existing single-device syncs; no proto or iOS changes.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [x] | P8b-S1 | Pure `SyncPlanner` (`internal/sync/planner.go`) + unit tests | budget-server | Agent |
| [x] | P8b-S2 | Wire `FinanceKitSync` (`PushChanges`) to `SyncPlanner` | budget-server | Agent |
| [x] | — | Exit check passed | — | Human |

## Tasks

### P8b-S1 Pure `SyncPlanner`

Add `internal/sync/planner.go` and `internal/sync/planner_test.go` with zero DB or provider dependencies.

- **Input types:**
  - `IncomingTransaction`: `ExternalID string`, `Amount decimal.Decimal`, `Name string`, `MerchantName *string`, `Date time.Time`, `Pending bool`, `Rejected bool`
  - `ExistingTransaction`: `ExternalID string`, `TransactionID uuid.UUID`, `Amount decimal.Decimal`, `Name string`, `MerchantName *string`, `Date time.Time`, `Pending bool`
  - `BalanceInput`: `Amount decimal.Decimal`, `AsOf time.Time`
  - `PlanInput`: `Transactions []IncomingTransaction`, `DeletedIDs []string`, `Reconcile bool`, `PresentIDs []string`, `SyncCutoffDate *time.Time`, `Balance *BalanceInput`, `ExistingBalanceAsOf *time.Time`, `CreditLimit *decimal.Decimal`, `Existing map[string]ExistingTransaction`
- **Output (`SyncPlan`):**
  - `Inserts []InsertOp`, `Updates []UpdateOp`, `Deletes []DeleteOp`
  - `Balance *BalanceOp`, `CreditLimit *decimal.Decimal`
  - `Counts` (`Inserted`, `Updated`, `Deleted`, `Unchanged`)
- **Rules in `Plan(in PlanInput) SyncPlan`:**
  - `Rejected`: if `ExternalID` is in `Existing` → `Delete`; otherwise skip.
  - Linked (`ExternalID` in `Existing`): emit `Update` only if `(Amount, Name, MerchantName, Date, Pending)` differs; otherwise increment `Unchanged`.
  - Unlinked: if `SyncCutoffDate != nil && !tx.Pending && tx.Date.Before(*SyncCutoffDate)` → skip and increment `Unchanged`; otherwise emit `Insert`.
  - `DeletedIDs`: for each ID in `Existing` (not already deleted in this batch) → `Delete`.
  - `Reconcile`: for each ID in `Existing` not in `PresentIDs` (and not already deleted) → `Delete`.
  - `Balance`: emit `Balance` only if `in.Balance != nil` and (`ExistingBalanceAsOf == nil || !in.Balance.AsOf.Before(*ExistingBalanceAsOf)`).
  - `CreditLimit`: pass through if non-nil.
  - Deduplicate repeated `ExternalID`s within a single batch deterministically (last write wins, or consistent order).

Acceptance: table-driven unit tests in `planner_test.go` covering every rule above with plain structs and no mocks.

### P8b-S2 Wire `FinanceKitSync` to `SyncPlanner`

Refactor `FinanceKitSync` (`internal/operator/actions/financekit_sync.go`) to act as a thin transactional runner around `sync.Plan`:

1. Inside one DB transaction: lock & authorize the link (`FindAccountLinkForUpdate` + `expected_sync_version`).
2. Normalize FinanceKit inputs (transaction sign/name fallback, credit-limit-on-cash check, balance `booked`/`available` selection and sign).
3. Load `Existing` links + transactions (by incoming/deleted IDs, or all links on the account when `Reconcile` is true) and `sync.BalanceAsOf`.
4. Call `sync.Plan(input)`.
5. Execute `plan.Inserts`, `plan.Updates`, `plan.Deletes`, `plan.Balance`, `plan.CreditLimit`, and advance link sync state (`next_transaction_token`, `needs_reconcile`, `sync_version`, `last_synced_at`).

Keep DB/mock tests in `financekit_sync_test.go` focused on locking, authorization, version conflicts, normalization, and persistence; do not duplicate the `planner_test.go` rule matrix.

Acceptance: all existing `FinanceKitService` and `FinanceKitSync` tests pass with unchanged external behavior; `go test ./...` passes.

## Exit check

`budget-server` `PushChanges` runs through `SyncPlanner` with all tests green, ready for `P9-S1` to build take-over behavior on top of `Plan`.
