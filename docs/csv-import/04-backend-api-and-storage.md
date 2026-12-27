# 04 — Backend API, Database Schema & Execution Engine

Concrete Postgres schema, ConnectRPC contract (`CSVImportService`), transactional `Operator` execution, batch rollback semantics, and concurrency safety with `Plaid` and `FinanceKit` syncs in `budget-server`.

## 1. Database Schema (Migration `000017`)

The `transactions` table is **not altered** — no `notes`, `tags`, or import columns are added. Import lineage and rollback state live in two dedicated tables mirroring `plaid_transaction_links` and `financekit_transaction_links`.

### `000017_create_csv_import_tables.up.sql`

```sql
CREATE TABLE import_batches (
    id                  UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    filename            TEXT NOT NULL,
    status              SMALLINT NOT NULL, -- 1 = committed, 2 = rolled_back
    column_mapping      JSONB NOT NULL,
    balance_adjustments JSONB NOT NULL DEFAULT '{}'::jsonb, -- { "<account_uuid>": "<decimal_delta>" }
    inserted_count      INTEGER NOT NULL DEFAULT 0,
    updated_count       INTEGER NOT NULL DEFAULT 0,
    skipped_count       INTEGER NOT NULL DEFAULT 0,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    rolled_back_at      TIMESTAMPTZ NULL
);

CREATE INDEX idx_import_batches_created_at ON import_batches (created_at DESC);

CREATE TABLE csv_transaction_links (
    id                     UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    import_batch_id        UUID NOT NULL REFERENCES import_batches(id) ON DELETE CASCADE,
    transaction_id         UUID NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
    account_id             UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    source_key             TEXT NOT NULL,
    action                 SMALLINT NOT NULL, -- 1 = inserted, 2 = matched_updated, 3 = matched_unchanged
    previous_category_id   UUID NULL REFERENCES categories(id) ON DELETE SET NULL,
    previous_merchant_name TEXT NULL,
    previous_needs_review  BOOLEAN NOT NULL,
    created_at             TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_csv_tx_links_account_source UNIQUE (account_id, source_key)
);

CREATE INDEX idx_csv_tx_links_batch_id       ON csv_transaction_links (import_batch_id);
CREATE INDEX idx_csv_tx_links_transaction_id ON csv_transaction_links (transaction_id);
```

### Schema Notes

- **Clean re-import after rollback:** Rolling back a batch deletes its rows from `csv_transaction_links` (while keeping the `import_batches` audit row with `status = 2` and `rolled_back_at = NOW()`). That releases `uq_csv_tx_links_account_source` so the user can fix a mapping mistake and re-import the exact same CSV immediately.
- **Cascade safety:** Deleting an account or manually deleting a transaction cascades its `csv_transaction_links` rows cleanly (`ON DELETE CASCADE`), matching `plaid_transaction_links` and `financekit_transaction_links`.
- **Category delete safety:** `previous_category_id` uses `ON DELETE SET NULL` (categories today are disabled rather than deleted, so this is defensive).
- **Optional saved column presets:** Can be stored later in `instance_settings` under a `"csv_import"` JSONB namespace (`docs/settings.md`) with zero additional migrations.

## 2. ConnectRPC Contract (`proto/csvimport/v1/csvimport.proto`)

`CSVImportService` mounts on the unauthenticated web Connect server in `api/connect.go` alongside `AccountService`, `TransactionService`, and `SettingsService`.

### Why Stateless Preview + Compact-Override Commit?

Rather than creating server-side temp upload tables or in-memory staging sessions (which break on container restarts and require TTL garbage collection):

- A 10-year personal transaction CSV (~15,000–25,000 rows) is `~2–4 MB` raw UTF-8.
- `PreviewImport` accepts the raw CSV bytes + mapping config and computes a deterministic `ImportPreview` plus an optimistic concurrency digest (`state_hash`).
- `CommitImport` accepts the same raw CSV bytes + mapping config + **only the user's compact deltas/overrides** (moved cutoffs, polarity toggles, manual pairs, row skips/opt-ins, conflict overrides, split decisions) + `expected_state_hash`.
- Server re-parses canonically inside `CommitImport` before executing inside `Operator`, guaranteeing zero client-tampered decimals and full statelessness across server restarts.

### Service & Key Messages

```protobuf
syntax = "proto3";

package csvimport.v1;

import "google/protobuf/timestamp.proto";

option go_package = "github.com/carson-networks/budget-server/internal/connecthandlers/gen/csvimport/v1";

service CSVImportService {
  rpc PreviewImport(PreviewImportRequest) returns (PreviewImportResponse);
  rpc CommitImport(CommitImportRequest) returns (CommitImportResponse);
  rpc ListImportBatches(ListImportBatchesRequest) returns (ListImportBatchesResponse);
  rpc RollbackImportBatch(RollbackImportBatchRequest) returns (RollbackImportBatchResponse);
}
```

#### Core Request Configuration (Shared by Preview & Commit)

| Message | Key Fields |
|---|---|
| `ColumnMapping` | `delimiter` (`","` / `";"` / `"\t"`), `skip_rows`, `has_header`, `date_column`, `date_format` (empty = auto-detect), `amount_mode` (`SINGLE_SIGNED` \| `DEBIT_CREDIT`), `amount_column`, `debit_column`, `credit_column`, `name_column`, `merchant_column`, `account_column`, `category_column`, `external_id_column` |
| `AccountMapping` | `csv_account_name` (empty for single-account file), `action` (`MAP_EXISTING` \| `SKIP`), `target_account_id`, `sign_polarity` (`AUTO` \| `NORMAL` \| `INVERTED`), `manual_balance_mode` (`KEEP_BALANCE` \| `ADJUST_BALANCE`), optional `cutoff_date` (`YYYY-MM-DD`) |
| `CategoryMapping` | `csv_category_name`, `action` (`MAP_EXISTING` \| `LEAVE_UNCATEGORIZED` \| `SKIP_ROWS`), `target_category_id` |
| `ImportOptions` | `max_date_window_days` (default `7`, `0..14`), `overwrite_existing_categories` (`bool`, default `false`) |

*(Inline manual account creation in Step 2 and inline child category creation in Step 3 call the existing `AccountService.CreateAccount` and `CategoryService.CreateCategory` RPCs directly before calling `PreviewImport`, keeping account/category validation in one place — note: `CreateAccount` and `CreateCategory` should return the created `id` in their response, or the client resolves it via refreshed list query; adding optional `string id = 2` to `CreateAccountResponse` and `CreateCategoryResponse` is a non-breaking protobuf addition and avoids heuristic lookup by name.)*

#### Preview Response (`PreviewImportResponse`)

- `state_hash`: SHA-256 digest of current DB rows & CSV links across mapped accounts in the preview window.
- `detected_date_format`, `date_format_ambiguous` (`bool`).
- `parse_warnings[]`: `{ row_index, line_number, message }`.
- `accounts[]` (`AccountImportPreview`):
  - `account_id`, `csv_account_names[]`
  - `resolved_polarity` (`NORMAL` \| `INVERTED`), `polarity_confidence` (`HIGH` \| `LOW`), `sign_mismatch_warning` (`bool`)
  - `default_cutoff_date`, `active_cutoff_date` (`YYYY-MM-DD`, empty if account has no existing rows)
  - `counts`: `{ matched_update, matched_unchanged, history_import, needs_attention, split_groups, overlap_unmatched, skipped_by_category, already_imported, existing_only }`
  - `entries[]` (`TimelineEntry`): discriminated union of:
    - `MatchedEntry` (`csv_row`, `existing_tx`, `score`, `confidence`, `will_update_category`, `has_category_conflict`, `will_fill_merchant`)
    - `SplitGroupEntry` (`group_id`, `existing_tx`, `csv_rows[]`, `default_category_id`, `is_synced_account`)
    - `CsvOnlyEntry` (`csv_row`, `region`: `HISTORY` \| `OVERLAP`, `default_action`: `IMPORT` \| `SKIP`, `already_imported`, `pending_hint_tx_id`)
    - `ExistingOnlyEntry` (`existing_tx`, `pending_hint_csv_row_index`)

#### Compact Commit Overrides (`CommitImportRequest`)

In addition to `csv_data`, `filename`, `column_mapping`, `account_mappings`, `category_mappings`, `options`, and `expected_state_hash`:

- `row_overrides[]`: `{ csv_row_index, decision: IMPORT | SKIP | MANUAL_PAIR | UNMATCH | KEEP_CATEGORY | OVERWRITE_CATEGORY | SET_CATEGORY, manual_target_tx_id?, override_category_id? }`
- `split_overrides[]`: `{ group_id, resolution: KEEP_EXISTING | SKIP_ALL | IMPORT_SPLITS, chosen_category_id? }`

### HTTP Body Size & Timeout Limits

- `api/connect.go` already sets `WriteTimeout = 5 * time.Minute` (`docs/sync-architecture.md`).
- Set `ReadTimeout` / explicit `connect.WithReadMaxBytes(25 << 20)` on `CSVImportService` (default Connect read limit is smaller; `25 MiB` accommodates `20 MB` CSV + JSON/proto framing safely).

## 3. Transactional Execution Engine (`Operator` Actions)

### `actions.CommitCSVImport`

Runs as a single `Operator` action inside one Postgres transaction (`internal/operator/operator.go`):

1. **Validate inputs & lock accounts:**
   - Sort mapped `account_id`s deterministically (prevents deadlocks) and lock each via `writer.Account.FindByIDForUpdate`.
   - Validate every mapped `target_category_id` (and override `category_id`) exists, `!IsDisabled`, and `!IsParent` (same invariants as `CreateTransaction` / `UpdateTransaction`).
2. **Optimistic concurrency check (`state_hash`):**
   - Load existing transactions and `csv_transaction_links` for locked accounts in the relevant date range and recompute `state_hash`.
   - If `actual_hash != expected_state_hash`: return `ErrImportStateChanged` → `connect.CodeAborted` (UI prompts user to refresh preview without losing mappings/overrides).
3. **Re-run pure planner + apply overrides:**
   - Run `internal/csvimport/planner.PlanCommit(...)` to produce the exact ordered list of `Inserts`, `Updates`, `Links`, and `BalanceAdjustments`.
   - Verify no `ManualPair` target `transaction_id` is claimed twice or missing.
4. **Persist batch:**
   - Insert `import_batches` row (`status = committed`).
   - Execute inserts (`writer.Transaction.Insert`) and matching `csv_transaction_links` (`action = inserted`). Use batch insert or prepared statements inside the transaction so 10,000 rows commit in `< 1s`.
   - Execute matched updates (`writer.Transaction.Patch` touching only `CategoryID`, `MerchantName` when empty, and `NeedsReview`) and insert `csv_transaction_links` with `previous_category_id`, `previous_merchant_name`, `previous_needs_review` snapshots.
   - Apply `BalanceAdjustments` **only** to `Manual` accounts whose `manual_balance_mode == ADJUST_BALANCE` (never to `Plaid` or `FinanceKit` accounts!).
5. **Commit:** Single Postgres `COMMIT`. Any error rolls back the entire import atomically — no half-imported CSVs.

### `actions.RollbackCSVImport`

Runs as a single `Operator` action inside one Postgres transaction:

1. Lock the `import_batches` row (`SELECT ... FOR UPDATE`). If already `rolled_back`, return idempotent success or `FailedPrecondition`.
2. Load all `csv_transaction_links` for `batch_id`; lock affected `accounts` in sorted UUID order.
3. For each link:
   - `action == inserted`: delete transaction (`writer.Transaction.Delete`, ignoring `sql.ErrNoRows` if user already deleted it manually).
   - `action == matched_updated`: fetch current transaction; restore `category_id = previous_category_id`, `merchant_name = previous_merchant_name`, `needs_review = previous_needs_review` (if the transaction still exists).
     - *Safety detail:* If a `previous_category_id` was `NULL`, `TransactionPatch` must support explicitly clearing `category_id` back to `NULL` (distinct from "field omitted" in normal partial patches — use a dedicated `ClearCategoryID` flag or `RestoreFromCSVLink` storage method).
4. Reverse recorded `balance_adjustments` on any manual accounts that were adjusted during commit (for accounts still existing).
5. Delete all `csv_transaction_links` for `batch_id` and mark `import_batches.status = rolled_back`, `rolled_back_at = NOW()`.

## 4. Concurrency & Safety with Plaid / FinanceKit Sync

| Interaction | Guarantee |
|---|---|
| **Plaid / FinanceKit sync runs concurrently with `CommitImport`** | `Operator` processes all write actions sequentially through a single worker queue (`internal/operator/operator.go`), AND `CommitImport` verifies `expected_state_hash` after acquiring `FindByIDForUpdate` on accounts. Concurrent syncs cannot interleave mid-import. |
| **Future Plaid or FinanceKit updates on CSV-categorized transactions** | `SyncPlanner` (`docs/sync-architecture.md`) explicitly never overwrites user-assigned `category_id` or cleared `needs_review`. Categories applied by CSV import are permanently preserved across future syncs (including `pending → booked` transitions). |
| **Future FinanceKit full resync (`reconcile`) or Plaid `removed` events** | Both `PlaidSync` and `FinanceKitSync` only delete transactions present in `plaid_transaction_links` / `financekit_transaction_links`. Historical transactions inserted by CSV import have links only in `csv_transaction_links`, so provider syncs will never touch or orphan-delete them. |
| **FinanceKit 14-day take-over (`sync_cutoff_date`)** | Unclaimed take-over matching (`docs/financekit-sync.md`) only queries `financekit_transaction_links`, so CSV-inserted rows do not interfere with phone take-overs. |

## 5. Package Layout in `budget-server`

```
proto/csvimport/v1/
  csvimport.proto                    # CSVImportService contract

scripts/db_migrations/migrations/
  000017_create_csv_import_tables.up.sql
  000017_create_csv_import_tables.down.sql

internal/csvimport/                  # Pure domain engine (zero DB dependencies)
  parser/
    csv.go                           # RFC 4180 parse, BOM/delimiter, date/decimal parsing
    normalize.go                     # Text canonicalization, token sets, trigrams, source_key
    polarity.go                      # Per-account Normal vs Inverted hypothesis testing
  matcher/
    score.go                         # S_date, S_text, S_order, S_status, confidence bands
    bipartite.go                     # Connected components + exact Hungarian 1-to-1 assignment
    splits.go                        # Pass 2 N-to-1 bounded subset-sum detector
    diagnostics.go                   # Pass 3 pending/tip & opposite-sign hints
  planner/
    types.go                         # Pure PlanInput / PreviewPlan / CommitPlan types
    planner.go                       # Per-account cutoff partitioning + override application
    state_hash.go                    # Deterministic optimistic concurrency hash

internal/storage/csvimport/
  models.go                          # ImportBatch, CSVTransactionLink
  reader.go                          # ListBatches, FindLinksByAccountAndKeys, FindLinksByBatch
  writer.go                          # InsertBatch, MarkRolledBack, BulkInsertLinks, DeleteLinksByBatch

internal/operator/actions/
  csv_import_commit.go               # CommitCSVImport action (+ tests)
  csv_import_rollback.go             # RollbackCSVImport action (+ tests)

internal/connecthandlers/v1/csvimport/
  service.go                         # PreviewImport, CommitImport, ListImportBatches, RollbackImportBatch
  mapper.go                          # Proto <-> internal/csvimport conversion
```
