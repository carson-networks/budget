# 02 — Matching Algorithm, Scoring & Edge Cases

Pure deterministic algorithm (`internal/csvimport/matcher`) that pairs normalized CSV rows against existing `budget-server` transactions, resolves collisions globally, detects N-to-1 split transactions, and handles real-world banking anomalies safely.

## 1. Matching Pipeline Overview

Matching runs independently per mapped `account_id` in four ordered passes:

```
Normalized CSV rows (for account, excluding skipped categories)
        │
        ▼
Pass 0: Link Fast-Path (csv_transaction_links.source_key)
        │  └─► AlreadyImported (prevents duplicate re-imports)
        ▼
Pass 1: 1-to-1 Optimal Bipartite Matching (exact signed amount, |Δd| <= window)
        │  ├─► High confidence (>= 0.78): Auto-matched
        │  └─► Medium confidence (0.45..0.77): Proposed match (needs attention)
        ▼
Pass 2: N-to-1 Split-Sum Detection (unmatched CSV subsets summing to 1 unmatched DB tx)
        │  └─► SplitCandidate group (flagged for explicit user resolution)
        ▼
Pass 3: Soft Diagnostics on Remaining Unmatched Rows (non-binding hints)
        ├─► Pending / Tip-Delta hint (against pending DB rows within +30% / ±5d)
        └─► Opposite-sign warning (suggests flipping account sign polarity)
```

Every pass is pure and deterministic: identical inputs always produce identical pairings and tie-breaking order.

## 2. Pass 0 — Idempotent Link Fast-Path

Before running heuristic matching, check each CSV row's `source_key` against active rows in `csv_transaction_links` for `account_id`:

- If a link exists and points to a live `transactions.id`:
  - Remove both the CSV row and that DB transaction from heuristic pools.
  - Classify the row as **`AlreadyImported`**.
  - If the CSV now maps a different category (e.g., the user updated their category mapping and re-ran), follow the normal category-update policy (fill if currently uncategorized, or offer update when Overwrite is enabled) — **never** insert a duplicate transaction.

## 3. Pass 1 — Candidate Generation & Multi-Signal Scoring

### Hard Gates

A CSV row `c` and an existing DB transaction `d` form a candidate edge `(c, d)` if and only if:

1. **Account equality:** `c.TargetAccountID == d.AccountID`.
2. **Exact signed amount equality:** `c.NormalizedAmount.Equal(d.Amount)` (polarity already resolved per account in [01 — Parsing & normalization](01-parsing-and-normalization.md)).
3. **Date window:** `|dayDiff(c.DateUTC, d.DateUTC)| <= maxDateWindowDays` (default `7`, configurable `0..14`).

### Composite Match Score (`0.00` – `1.00`)

Every candidate edge `(c, d)` receives a weighted score:

$$
\text{Score}(c, d) = 0.45 \cdot S_{\text{date}} + 0.40 \cdot S_{\text{text}} + 0.05 \cdot S_{\text{order}} + 0.10 \cdot S_{\text{status}}
$$

#### 3.1 Date Proximity (`S_date`, weight `0.45`)

Bank transactions routinely post 1–3 days after the swipe/authorization date, and UTC midnight conversion introduces ±1 day drift against FinanceKit timestamps. Use a smooth non-linear decay table:

| `\|Δd\|` (calendar days) | `S_date` | Rationale |
|---|---|---|
| `0` | `1.00` | Exact calendar date match |
| `1` | `0.92` | Absorbs UTC/local timezone boundary & next-day posting |
| `2` | `0.80` | Common weekend / ACH posting lag |
| `3` | `0.65` | Typical credit card settlement lag |
| `4` | `0.48` | Holiday weekend settlement |
| `5` | `0.32` | Extended lag (hotel / travel / check clearing) |
| `6` | `0.18` | Tail of window |
| `7` | `0.08` | Hard boundary (prevents weekly recurring collisions) |
| `> 7` (if custom window up to 14) | `max(0.02, 0.08 - 0.01 * (Δd - 7))` | Strictly below 7-day matches |

#### 3.2 Text & Merchant Similarity (`S_text`, weight `0.40`)

Both sides can carry up to two text strings:
- CSV side: `csvTexts = nonEmpty(c.Name, c.Merchant)` (e.g., raw Original Statement + cleaned Merchant).
- DB side: `dbTexts = nonEmpty(d.TransactionName, d.MerchantName)`.

Compute the best pairwise similarity across the Cartesian product `csvTexts × dbTexts`:

$$
S_{\text{text}}(c, d) = \max_{a \in \text{csvTexts},\; b \in \text{dbTexts}} \text{textSim}(a, b)
$$

Where `textSim(a, b)` on canonicalized forms ([01 — Parsing & normalization](01-parsing-and-normalization.md#5-text-canonicalization-for-matching-only)) is:

- `1.00` if `a.canonical == b.canonical` and non-empty.
- `0.50 * tokenContainment(a, b) + 0.30 * tokenJaccard(a, b) + 0.20 * trigramDice(a, b)` otherwise, where:
  - `tokenContainment(A, B) = |A ∩ B| / min(|A|, |B|)` — handles asymmetric verbosity like `"starbucks"` vs. `"starbucks store austin"`.
  - `tokenJaccard(A, B) = |A ∩ B| / |A ∪ B|` — penalizes extra unrelated words.
  - `trigramDice(A, B) = 2 * |tri(A) ∩ tri(B)| / (|tri(A)| + |tri(B)|)` — catches abbreviations and spacing differences like `"wholefoods"` vs. `"whole foods"` or `"amzn"` vs. `"amazon"`.
- If either side has no usable tokens after normalization (e.g., blank description), `textSim = 0.0`.

#### 3.3 Posting-Lag Directionality (`S_order`, weight `0.05`)

When a bank records a posted date after the purchase date (`0 <= d.DateUTC - c.DateUTC <= 3` days), award `S_order = 1.0`. If `d` is earlier than `c` by 1 day (timezone shift), award `0.6`. Otherwise `0.2`. This cleanly breaks ties when a recurring charge could plausibly match an earlier or later neighbor.

#### 3.4 Status & Review State (`S_status`, weight `0.10`)

- Booked DB row (`!d.Pending`) and uncategorized (`d.CategoryID == nil`): `1.0`
- Booked DB row (`!d.Pending`) and already categorized: `0.8`
- Pending DB row (`d.Pending`): `0.4`

Booked rows are preferred over pending duplicates if both exist briefly in the account, and ties between identical same-day rows prefer the uncategorized one.

### Confidence Bands & Minimum Threshold

| Score Range | Band | Default Behavior | Example |
|---|---|---|---|
| `>= 0.78` | **High** | Auto-matched (`~ Update` or `= Unchanged`) | Exact amount + `Δd <= 2` + clear text match (`S_text >= 0.65`), OR `Δd = 0` + moderate text match (`S_text >= 0.45`) |
| `0.45 – 0.77` | **Medium (Needs Attention)** | Proposed match, flagged amber in Step 4 for user confirmation | Exact amount + `Δd = 4..7` with matching merchant, OR `Δd <= 1` where user renamed merchant completely (`S_text = 0.0`, score `~0.58`) |
| `< 0.45` | **No Match** | Not auto-paired (edge omitted from assignment; still shown as a candidate if user clicks **Link manually**) | Exact amount + `Δd = 6` + completely unrelated merchants (`score ~0.19`) |

**Zero-text-similarity guard:** Even when `S_text == 0.0` (e.g., user renamed `"AMZN MKTP"` to `"Mom's Birthday"` and didn't map Original Statement), a same-day unique exact-amount pair scores `0.45*1.0 + 0 + 0.05*1.0 + 0.10*1.0 = 0.60` → **Medium**, so it is surfaced for 1-click review rather than silently auto-applied or silently missed.

## 4. Global Optimal 1-to-1 Assignment (Why Greedy Fails)

### Why Greedy Matching Breaks

Consider a common weekly coffee purchase (`-$5.50`):

- CSV: `C1` (May 1), `C2` (May 4)
- DB: `D1` (May 2), `D2` (May 10)

Both `C1` and `C2` are within 7 days of `D1`. A naive greedy pass that processes `C2` first or picks `C2 → D1` (`Δd = 2`) leaves `C1` unable to reach `D2` (`Δd = 9 > 7`), dropping a valid match! Globally optimal matching assigns `C1 → D1` (`Δd = 1`) and `C2 → D2` (`Δd = 6`), maximizing total matched weight and pairing both transactions.

### Exact Component-Wise Hungarian Algorithm

Because `amount` is a hard equality gate, the candidate bipartite graph naturally shatters into tiny independent connected components grouped by `(account_id, exact_signed_amount)`:

1. Group CSV rows and DB rows by `exact_signed_amount` (using normalized fixed-scale string key).
2. Build edges `(c, d)` where `|Δd| <= window` and `Score(c, d) >= 0.45`.
3. Split into connected components via BFS/DFS:
   - **Size `1×1` (>95% of all transactions):** Direct `O(1)` match.
   - **Size `m×n` (typically `2×2` to `10×10`):** Run exact **Maximum-Weight Bipartite Matching** (Hungarian / Jonker-Volgenant algorithm on integer-scaled weights `W = round(Score * 10000)` with zero-weight dummy nodes for unmatched rows so an edge is only taken if `Score >= 0.45`).
   - **Degenerate large component guard (`max(m, n) > 150`, e.g., hundreds of identical `$2.75` transit taps):** Partition chronologically into overlapping windows of `<= 100` rows or run sparse min-cost max-flow (`O(V E log V)`) so runtime remains `< 50 ms` even on 25,000-row imports.
4. **Deterministic tie-breaking:** Before solving, sort CSV nodes by `(DateUTC, OriginalRowIndex)` and DB nodes by `(TransactionDate, CreatedAt, ID)`. Add an infinitesimal monotone perturbation only after exact weight equality so identical same-day charges always pair in stable chronological order.

## 5. Pass 2 — N-to-1 Split-Sum Detection

Personal finance tools that support split transactions export one bank charge (e.g., Target `-$100.00`) as multiple CSV rows (`-$60.00` Groceries, `-$40.00` Household) sharing the same date, account, and statement description. Because `budget` does not have a native split-transaction schema yet, Pass 1 leaves both CSV rows and the single `-$100.00` DB transaction unmatched.

Pass 2 runs on the **unmatched remainders** inside the overlap window:

### Algorithm

1. Group unmatched CSV rows by `(account_id, DateUTC)`.
   - *Note:* Only rows on the exact same calendar date are combined by default (exporting a split produces identical dates across child rows).
2. Within each date group, further partition by `sameSign` and optionally cluster rows that share `canonical_name` (or run across the date group if `len <= 16`).
3. For each unmatched DB transaction `d` on the same account with `|dayDiff(groupDate, d.DateUTC)| <= 7`:
   - Skip if `group.size < 2`.
   - Convert amounts to integer minor units (`cents`, or `1e-4` units).
   - Search for a subset `S` of size `2 <= |S| <= 8` such that:
     - `sum_{c ∈ S} c.Amount == d.Amount`
     - `avg_{c ∈ S} S_text(c, d) >= 0.35` **or** all rows in `S` have identical non-empty `canonical_name` and `max_{c ∈ S} S_text(c, d) >= 0.35`.
   - Bound subset search with dynamic programming / meet-in-the-middle (max `16` unmatched rows per day per account; if a day has `> 16` unmatched rows, restrict subset search to rows sharing identical `canonical_name` with `d`).
4. Rank valid subsets by `(allSameCanonicalName DESC, |Δd| ASC, avgTextSim DESC, |S| ASC)` and greedily claim disjoint `SplitCandidate` groups (`1 DB tx ↔ N CSV rows`).

### Safety Rules for Split Resolution

Because `d` may belong to a live `Plaid` or `FinanceKit` sync link:

- **Default resolution:** **Keep existing single transaction** (skip importing the `N` split rows; user can optionally pick one split row's category — defaulting to the largest-amount split — to apply to `d`).
- **Replace with split rows (manual accounts only, or with explicit warning):** For synced accounts, `budget-server` does **not** delete `d` during import because deleting a synced transaction breaks provider reconciliation or risks re-import on resync. If a user still wants individual split rows on a synced account, the UI warns clearly that it will create duplicate net totals unless they manage the original row manually.

## 6. Pass 3 — Non-Binding Soft Diagnostics

Pass 3 never creates automatic matches, but attaches actionable hints to `ImportPreview`:

1. **Pending / Tip-Delta Hint:** For each unmatched `d` with `d.Pending == true` and unmatched CSV row `c` on the same account with same sign, `|Δd| <= 5`, `S_text(c, d) >= 0.65`, and `|c.Amount| > |d.Amount|` within `+30%` (classic restaurant pre-auth `-$40.00` vs. settled tip `-$48.00`): attach a `PendingAmountDeltaHint` linking `c` and `d` so the user can either wait for bank settlement or manually pair them (which assigns `c`'s category to `d`; when Plaid/FinanceKit later books `d` at `-$48.00`, `SyncPlanner` preserves the user-assigned `category_id`).
2. **Opposite-Sign Hint:** As described in [01 — Parsing & normalization](01-parsing-and-normalization.md#per-account-polarity-resolution-normal-vs-inverted), flag accounts where unmatched rows strongly match opposite-sign DB rows.

## 7. Edge-Case Matrix

| Edge Case | How the Algorithm Handles It |
|---|---|
| **Duplicate identical purchases same day** (e.g., two `-$5.25` coffees on May 10) | `occurrence_index` gives distinct fingerprints; 1-to-1 bipartite matching pairs 2 CSV ↔ 2 DB cleanly. If DB has 1 and CSV has 2, 1 pairs and 1 surfaces as unmatched in overlap (`Skip` by default, toggleable to `Import`). |
| **Weekly recurring same-amount charge** (every 7 days) | `Δd = 0` (`S_date = 1.00`) overwhelmingly beats `Δd = 7` (`S_date = 0.08`) under global max-weight matching; prevents off-by-one cascading shifts across weeks. |
| **Purchase + Refund of identical amount within 7 days** (`-$50.00` and `+$50.00`) | Hard signed-amount equality (after per-account polarity resolution) prevents cross-matching a debit with a credit. |
| **Cross-account transfer / CC payment** (`-$500` Checking, `+$500` Credit Card same day) | Hard `account_id` gate isolates matching strictly per account. |
| **UTC midnight / timezone drift** (FinanceKit `23:45` local = next day UTC vs. CSV local date) | `S_date(1) = 0.92` and `S_order(db = csv - 1d) = 0.6` ensure ±1 day shift scores in the High band whenever text agrees. |
| **User renamed merchant in source tool** (CSV `Merchant = "Rent"`, DB `TransactionName = "ZELLE TO JANE DOE"`) | If CSV also exports `Original Statement`, `S_text` uses `max()` across all pairs so raw statement still matches `TransactionName`. If only renamed text exists, same-day unique amount scores `~0.60` (Medium band → surfaced for 1-click confirmation). |
| **Pending transaction already in DB, settled row in CSV** | Exact-amount pending match succeeds (`S_status = 0.4`, still High/Medium); assigning `category_id` persists when Plaid/FinanceKit later updates `pending: true → false` (`docs/sync-architecture.md`). Tip-altered pending amounts surface via Pass 3 hint. |
| **Zero-amount (`$0.00`) auth holds** | Parsed validly; matched only when `S_text >= 0.50` and `|Δd| <= 2` (extra guard against pairing unrelated `$0.00` rows); flagged with an info badge in review. |
| **Boundary match straddling the cutoff** (CSV date is 2 days *before* earliest DB date, DB posted 2 days later) | Pass 1 matches across the entire account before cutoff partitioning; matched rows are never duplicated into the History block even if `c.DateUTC < cutoff_date`. |
| **Re-uploading an overlapping CSV** | Pass 0 (`csv_transaction_links.source_key`) catches previously imported or linked rows immediately and classifies them as `AlreadyImported`. |
| **Brand-new or empty account (`0` existing DB rows)** | Passes 0–3 are no-ops; all rows flow directly to History (`+ Import`) with sign verification prompt. |
