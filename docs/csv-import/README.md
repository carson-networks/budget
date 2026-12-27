# CSV Import Architecture

Design specifications for a generic, brand-free CSV transaction importer in `budget` and `budget-server` that backfills historical transactions and transfers prior categorization onto existing synced or manual accounts without duplicating records or overwriting live balances.

## Motivation

Users migrating from another personal finance tool or bringing in history from institutions that only sync a limited lookback window (via Plaid or FinanceKit) face two intertwined problems:

1. **Re-categorization burden:** Existing synced transactions arrive uncategorized (`category_id = NULL`, `needs_review = true`), even when the user already categorized them elsewhere.
2. **History overlap & cutoff:** A CSV export spans both *pre-sync history* (transactions absent from `budget`) and an *overlap window* (transactions already synced into `budget`, possibly with 1–7 day posting lag, cleaned vs. raw descriptions, inverted signs, or split rows).

The importer solves both in one reviewable workflow: map columns, map accounts and categories, inspect a per-account git-diff timeline with an adjustable cutoff line, and commit atomically with full undo support.

## End-to-End Architecture

```
Web UI (budget — /import)                     budget-server
─────────────────────────                     ─────────────
1. Upload & Map Columns (local RFC 4180 preview)
2. Map Accounts (existing / create manual / skip)
3. Map Categories (existing child / create child / uncategorized / skip)
        │
        ▼ (raw CSV + mappings + options)
   CSVImportService.PreviewImport ──────────► internal/csvimport/parser (encoding/csv + decimal)
                                                      │
                                              internal/csvimport/matcher (1-to-1 optimal + N-to-1 splits)
                                                      │
                                              internal/csvimport/planner (per-account cutoff + diff plan)
        ◄─────────── ImportPreview ───────────────────┘
        │
4. Review & Cutoff (git-diff timeline, overrides)
        │
        ▼ (raw CSV + mappings + compact overrides + expected_state_hash)
   CSVImportService.CommitImport ───────────► Operator (single Postgres tx, FOR UPDATE accounts)
                                                      │
                                              transactions + import_batches + csv_transaction_links
        ◄─────────── CommitImportResponse ────────────┘
        │
5. Summary & Optional Rollback ─────────────► CSVImportService.RollbackImportBatch
```

## Core Design Principles

1. **Generic & brand-free:** The UI exposes a neutral CSV column mapper with header-name heuristics (no third-party product names, logos, or vendor-specific flows).
2. **Pure deterministic planner:** Mirrors `internal/sync/planner` (`docs/sync-architecture.md`). Parsing, polarity detection, scoring, bipartite matching, split detection, and cutoff partitioning live in pure Go packages (`internal/csvimport/*`) with zero database dependencies and exhaustive unit tests.
3. **Server as decimal authority:** Client-side CSV parsing is strictly for fast Step 1–3 column preview and extracting distinct account/category values. `budget-server` re-parses the uploaded CSV canonically using `encoding/csv` and `shopspring/decimal` (never `float64`) for both `PreviewImport` and `CommitImport`.
4. **Non-destructive defaults:**
   - Already-categorized transactions are preserved by default unless the user flips the UI toggle to overwrite (uncategorized matches are always updated).
   - Unmatched CSV rows *inside* the overlap window default to `Skip` rather than risking duplicate bank transactions; unmatched CSV rows *older* than the per-account cutoff default to `Import`.
   - Synced account balances (`Plaid`, `FinanceKit`) are never mutated by CSV imports.
5. **Unchanged `transactions` table:** No new columns are added to `transactions`. Unmapped columns (notes, tags, etc.) are dropped cleanly. Import lineage and rollback snapshots live in dedicated `import_batches` and `csv_transaction_links` tables.
6. **Idempotent & reversible:** Every committed batch records row fingerprints and pre-update field snapshots so re-uploading an overlapping CSV skips already-imported rows and any batch can be rolled back atomically.

## Document Map

| Document | Scope |
|---|---|
| [01 — Parsing & normalization](01-parsing-and-normalization.md) | RFC 4180 ingestion, generic column mapping & header heuristics, decimal & date parsing, per-account sign polarity resolution, text canonicalization, and idempotent row fingerprinting |
| [02 — Matching algorithm](02-matching-algorithm.md) | Hard gates, multi-signal scoring, confidence bands, global maximum-weight bipartite matching, N-to-1 split-sum detection, pending/tip diagnostics, and edge-case matrix |
| [03 — Cutoff & diff review](03-cutoff-and-diff-review.md) | Per-account default cutoff calculation, interactive cutoff divider, git-diff row states & overrides, category conflict rules, split resolution UX, and manual vs. synced balance semantics |
| [04 — Backend API & storage](04-backend-api-and-storage.md) | Postgres migration `000017`, `CSVImportService` ConnectRPC contract, stateless preview + compact-override commit, `Operator` execution, batch rollback, and Plaid/FinanceKit sync safety |
| [05 — Web UI wizard](05-web-ui-wizard.md) | 5-step Mantine v8 wizard, TanStack Query + Zustand split ownership (`spec/arch.md`), inline account/category creation, virtualized diff timeline, batch history/undo, and testing strategy |

## Non-Goals (Deferred)

- **Notes & tags storage:** Deferred until `transactions` gains first-class `notes` or `tags` columns.
- **Native split-transaction model:** `budget` does not model parent/child splits yet; this design detects N-to-1 split sums during review and provides safe resolution actions without introducing a split schema.
- **Multi-currency / FX conversion:** Matches current USD-only behavior (`docs/follow-ups.md`).
- **OFX / QIF / QFX formats:** Out of scope; `internal/csvimport/planner` consumes normalized records so alternate file parsers can plug into the same matching and cutoff engine later.
- **Automated recurring file ingestion:** Imports are explicitly user-initiated in the web UI.

## Recommended Implementation Phases

1. **Phase 1 — Core Go engine:** `internal/csvimport/parser`, `matcher`, and `planner` with table-driven unit tests covering all edge cases in [02 — Matching algorithm](02-matching-algorithm.md).
2. **Phase 2 — Storage, migrations & RPCs:** Migration `000017`, `internal/storage/csvimport`, `Operator` commit/rollback actions, `proto/csvimport/v1/csvimport.proto`, and `CSVImportService`.
3. **Phase 3 — Web wizard (Steps 1–3 & 5):** Upload, column mapping, account/category mapping with inline creation, basic preview table, commit, and batch rollback.
4. **Phase 4 — Interactive cutoff & diff polish (Step 4):** Virtualized per-account git-diff timeline, draggable/clickable cutoff handle, manual pairing modal, and N-to-1 split resolution UI.
