# 03 — Per-Account Cutoff & Git-Diff Review Model

How matched, unmatched, split, and historical transactions are partitioned around a per-account cutoff boundary and presented as a sequential git-diff timeline before anything is written to the database.

## 1. Why Cutoff Is Per-Account

Every account in `budget` has a different start date of live history:

- An Apple Card synced via `FinanceKit` might have full history back to 2022.
- A checking account connected via `Plaid` might only have 90 days of synced transactions.
- A newly created manual account (or closed historical account) has `0` existing transactions.

A single global cutoff date would either duplicate months of synced transactions on one account or drop years of un-synced history on another. Therefore, **each mapped account owns an independent cutoff date and timeline**.

## 2. Timeline Regions & Default Cutoff Calculation

After the matcher ([02 — Matching algorithm](02-matching-algorithm.md)) completes Passes 0–3 for an account, `internal/csvimport/planner` partitions the account's transactions using a `cutoff_date`:

### Default Cutoff Rule

1. **Empty account (`0` existing DB transactions):**
   - `cutoff_date = nil` (no overlap region).
   - Every valid, non-skipped CSV row defaults to **`+ Import (History)`**.
2. **Populated account (`>= 1` existing DB transactions):**
   - Let `earliest_db_date = min(d.DateUTC)` across existing DB transactions in that account.
   - Default `cutoff_date = earliest_db_date`.
   - **Boundary-match precedence:** If Pass 1 matched a CSV row `c` whose `c.DateUTC < cutoff_date` to an existing DB row `d` with `d.DateUTC >= cutoff_date` (e.g., purchase on Sept 30, bank posted Oct 2), `c` stays **`Matched`** in the overlap region and is **never** duplicated into the History region.

### How Cutoff Partitions Remaining Unmatched CSV Rows

For any CSV row not already claimed by Pass 0 (`AlreadyImported`), Pass 1 (`Matched`), or Pass 2 (`SplitCandidate`):

| Row Date vs. `cutoff_date` | Region | Default Action | Rationale |
|---|---|---|---|
| `c.DateUTC < cutoff_date` | **History (below cutoff)** | **`+ Import`** | Older than the account's existing records; safe historical backfill. |
| `c.DateUTC >= cutoff_date` | **Overlap (at/above cutoff)** | **`× Skip`** (flagged as overlap-unmatched) | Inside the live synced window; skipping by default prevents silent duplicates if a bank description or amount drifted, while letting the user opt in per row or manually pair it. |

### Interactive Cutoff Adjustment

The user can move an account's cutoff date up or down directly inside the sequential diff timeline (via a **"Move cutoff here"** control on any row or a date picker in the account header):

- **Moving cutoff earlier (older):** Converts newly above-cutoff unmatched CSV rows from `+ Import` to `× Skip` (useful when an account has sparse early activity and the user wants to trim historical backfill at a chosen month, e.g., start of the year).
- **Moving cutoff later (newer):** Converts newly below-cutoff unmatched CSV rows from `× Skip` to `+ Import`. If existing DB rows exist below the new cutoff date, the UI displays a warning callout showing the count of existing transactions in that date span so the user cannot accidentally double-import an active range.
- Moving the cutoff **never** breaks already-accepted Pass 1 matches unless the user explicitly unmatches them.

## 3. Git-Diff Timeline Representation

Each account renders as a single chronological list (default newest-first to match `TransactionsView`), interleaving existing `budget` rows and CSV rows into diff entries sorted by `(effective_date DESC, tie_breaker)`:

```
┌──────────────────────────────────────────────────────────────────────────────┐
│  ·  2026-12-26  Existing only      Trader Joe's               -$64.12        │
│                 (Not in CSV — after export date; left untouched)             │
├──────────────────────────────────────────────────────────────────────────────┤
│  ~  2026-12-22  Matched (High 96%) WHOLE FOODS MKT #104       -$82.40        │
│                 DB:  Uncategorized · Needs review                            │
│                 CSV: Groceries     · Reviewed · Merchant: Whole Foods        │
├──────────────────────────────────────────────────────────────────────────────┤
│  !  2026-12-20  Conflict (High 91%) TARGET 000182             -$45.10        │
│                 DB:  Household (kept)  vs.  CSV: Shopping                    │
│                 [ Keep existing ▾ ]                                          │
├──────────────────────────────────────────────────────────────────────────────┤
│  !  2026-12-18  Matched (Med 62%)  ZELLE TO JANE DOE          -$1200.00      │
│                 CSV: "Rent" (Δd = 0d, low text match)  [Accept] [Unmatch]    │
├──────────────────────────────────────────────────────────────────────────────┤
│  ⚡ 2026-12-15  Split group (2 → 1) TARGET 000182             -$100.00       │
│                 DB:  -$100.00 (Uncategorized)                                │
│                 CSV: -$60.00 Groceries + -$40.00 Household                   │
│                 (●) Keep existing (apply Groceries ▾)  ( ) Skip all          │
├──────────────────────────────────────────────────────────────────────────────┤
│  ?  2026-12-12  Unmatched CSV      LOCAL BAKERY                -$14.50       │
│                 (Inside overlap — skipped by default)  [Import] [Link…]      │
├══════════════════════════════════════════════════════════════════════════════┤
│  ─── Cutoff: 2026-10-01 ─── 412 older transactions to import (+ History) ─── │
├══════════════════════════════════════════════════════════════════════════════┤
│  +  2026-09-29  Import (History)   Whole Foods · Groceries    -$78.90        │
│  +  2026-09-27  Import (History)   Shell · Gas                -$41.20        │
│     … 410 more historical rows (2022-01-04 – 2026-09-26) [Expand all]        │
└──────────────────────────────────────────────────────────────────────────────┘
```

### Diff Entry States

| Gutter | State | Meaning | Written on Commit? |
|---|---|---|---|
| `+` | **Import (History / Opt-in)** | New transaction inserted from CSV. | **Insert** into `transactions` + link |
| `~` | **Matched — Update** | Paired with an existing DB transaction; applies category (and/or fills blank `merchant_name`, clears `needs_review`). | **Update** existing row + link |
| `=` | **Matched — Unchanged** | Paired with an existing DB transaction, but no fields will change (e.g., same category already set, or category conflict kept as existing, or `AlreadyImported`). | Link only (if not yet linked) |
| `!` | **Needs Attention** | Medium-confidence match (`0.45–0.77`), category conflict, or `$0.00` match. Has a clear default action and quick inline controls. | Per active decision |
| `⚡` | **Split Group** | 2–8 unmatched CSV rows summing to 1 unmatched DB transaction. | Per selected split resolution |
| `?` | **Unmatched CSV (Overlap)** | CSV row at/after cutoff with no match. Defaults to `Skip`; user can toggle to `+ Import` or manually pair to an unmatched DB row. | Skipped unless opted in / paired |
| `×` | **Skipped** | Excluded explicitly by user override, skipped CSV category, or parse error. | No write |
| `·` | **Existing Only (Context)** | Transaction already in `budget` with no paired CSV row (e.g., newer than CSV export, pending, or manually entered). Shown for chronological continuity. | No write (read-only context) |

## 4. Field-Update Policy on Matched & Inserted Rows

### 4.1 Matched Existing Transactions (`~ Update`)

| Field | Uncategorized DB Row (`category_id == NULL`) | Already-Categorized DB Row (`category_id != NULL`) |
|---|---|---|
| `category_id` | **Always set** to the mapped CSV category (when CSV row has a mapped category). | Controlled by global UI toggle **`Already-categorized transactions`**: **Keep existing** (default) or **Overwrite from CSV**, plus per-row override. If DB and CSV map to the *same* `category_id`, row is `= Unchanged`. |
| `needs_review` | Set to `false` whenever a mapped `category_id` is applied; otherwise unchanged. | Set to `false` if overwritten with a mapped `category_id`; otherwise unchanged. |
| `merchant_name` | Set to CSV `merchant` **only if** `db.merchant_name` is currently `NULL`/empty and CSV `merchant` is non-empty. Never overwrites an existing `merchant_name`. | Same (fill-when-empty only). |
| `transaction_name`, `amount`, `transaction_date`, `pending`, `account_id` | **Never modified** on matched rows — provider-synced bank facts remain authoritative. | **Never modified.** |

### 4.2 Newly Inserted Transactions (`+ Import`)

| Field | Value Written |
|---|---|
| `account_id` | Mapped target account ID |
| `category_id` | Mapped child `category_id` (or `NULL` if mapped to "Leave uncategorized" / unmapped) |
| `amount` | `normalized_amount` (post per-account polarity) |
| `transaction_name` | CSV `name` (fallback to CSV `merchant` if `name` column unmapped) |
| `merchant_name` | CSV `merchant` if mapped and non-empty (else `NULL`) |
| `transaction_date` | CSV `date` normalized to UTC midnight (`YYYY-MM-DDT00:00:00Z`) |
| `needs_review` | `false` when `category_id != NULL`; `true` when `category_id == NULL` |
| `pending` | `false` |

## 5. User Overrides in the Review Diff

Every row-level override is tracked as a compact delta keyed by `csv_row_index` (or `split_group_id`) rather than mutating the server preview object:

1. **Accept / Unmatch proposed match:** Unmatching a Pass 1 pair converts the CSV row to `? Unmatched CSV` (or `+ Import` if below cutoff) and returns the DB row to the `· Existing only` pool where it becomes eligible for manual pairing.
2. **Manual Pair (`Link…`):** Opens a picker listing unmatched existing DB transactions on the same account within `±14` days (sorted by exact amount match, then date proximity, then text similarity) — allows resolving renamed merchants or tip-altered pending transactions.
3. **Toggle Skip / Import on unmatched CSV row:** Switches any overlap `? Unmatched CSV` row to `+ Import`, or skips any historical `+ Import` row.
4. **Category conflict override:** Overrides the global Keep/Overwrite toggle for a single matched row (`Keep existing`, `Use CSV category`, or pick a different child category inline).
5. **Split group resolution:** Choose between:
   - **Keep existing + apply category** (default; picks the highest-amount split row's category, changeable via inline dropdown; skips inserting the N CSV rows).
   - **Skip all** (leaves existing DB row untouched and skips all N CSV rows).
   - **Import split rows anyway** (available with an inline warning badge; on synced accounts explicitly warns that the original synced transaction cannot be deleted automatically and totals will double-count unless resolved manually).

## 6. Account Balance Semantics on Commit

Because `budget-server` handles balances differently for synced vs. manual accounts (`docs/sync-architecture.md`, `internal/operator/actions/create_transaction.go`), CSV commits MUST follow strict balance rules:

| Account Type | `accounts.balance` on `+ Import` | `accounts.starting_balance` on `+ Import` | Rationale |
|---|---|---|---|
| **Synced (`Plaid`, `FinanceKit`)** | **Unchanged** | **Unchanged** | Authoritative balance comes from the provider's balance snapshot (`Executor.applyAccount`), not transaction sums. Backfilling 2022 history must never distort today's live bank balance. |
| **Existing Manual (`Manual`)** | **Unchanged by default** (per-account toggle: `Keep current balance` vs. `Add imported net total to balance`) | If `Keep current balance` is selected, `starting_balance` is unchanged (or optionally back-computed); if `Add imported net total` is selected, `balance += sum(inserted.amount)`. | Existing manual accounts usually already reflect the user's current balance; historical backfill should not corrupt it unless explicitly requested. |
| **Newly Created Manual Account (created inline in Step 2)** | If user enters a known current balance in Step 2, keep it (`starting_balance = current_balance - sum(inserted.amount)`); if left blank (`0`), compute `balance = sum(inserted.amount)`. | Derived consistently so `starting_balance + sum(transactions) == balance`. | Gives clean net-worth accuracy for closed or offline historical accounts. |

*(Matched `~ Update` rows never modify `amount`, so they never affect any account's balance.)*
