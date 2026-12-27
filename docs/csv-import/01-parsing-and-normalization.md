# 01 — CSV Ingestion, Column Mapping & Normalization

How arbitrary transaction CSV files are parsed, mapped to logical fields, normalized into canonical `budget-server` accounting semantics, and fingerprinted for idempotent re-imports.

## 1. Parsing Boundary (Client Preview vs. Server Authority)

Parsing runs in two places with distinct responsibilities:

| Stage | Where | Purpose |
|---|---|---|
| **Steps 1–3 (Wizard setup)** | Browser (`src/components/Import/csvParser.ts`) | Instant header extraction, delimiter detection, first-5-row live preview, and collecting unique CSV account & category names (plus row counts and date spans) with zero server round-trips. |
| **Steps 4–5 (`PreviewImport`, `CommitImport`)** | `budget-server` (`internal/csvimport/parser`) | Authoritative RFC 4180 parsing (`encoding/csv`) and exact decimal arithmetic (`shopspring/decimal`). Guarantees zero `float64` precision loss and avoids serializing 25k+ rows into giant protobuf JSON arrays. |

### File Constraints & Pre-Processing

- **Max upload size:** `20 MB` raw UTF-8 CSV (covers ~100k+ typical transaction rows; enforced via request validation and `http.MaxBytesReader`).
- **Encoding & BOM:** Strip leading UTF-8 BOM (`\xEF\xBB\xBF`). Reject non-UTF-8 binary files with `InvalidArgument`.
- **Line endings:** Normalize `\r\n` and `\r` to `\n`.
- **Delimiter auto-detection:** Inspect the first 10 non-empty lines for consistent field counts across `,` (default), `;`, and `\t`, with manual override in Step 1.
- **Preamble / header row:** Default header row is line `1` (`has_header = true`), with a configurable `skip_rows` offset (default `0`) for bank exports that include account metadata lines above the header.
- **Blank & summary lines:** Silently skip completely empty lines. Malformed lines (unparseable date or amount) are collected as `RowWarning` entries keyed by 1-based CSV line number rather than aborting the entire preview; rows with parse errors cannot be imported and are surfaced in Step 1 and Step 4.

## 2. Generic Logical Fields & Column Mapping

The importer never assumes a fixed column order or vendor schema. The user maps CSV columns to logical fields:

| Logical Field | Requirement | Target in `budget-server` | Notes |
|---|---|---|---|
| `date` | **Required** | `transactions.transaction_date` | Parsed to UTC midnight `YYYY-MM-DDT00:00:00Z`. |
| `amount` **or** (`debit` + `credit`) | **Required** (exactly one mode) | `transactions.amount` | Single signed column, or two unsigned columns (`credit - debit`). |
| `name` | **Required** (or fallback to `merchant`) | `transactions.transaction_name` | Raw description / bank statement text. If unmapped while `merchant` is mapped, `merchant` populates `transaction_name`. |
| `merchant` | Optional | `transactions.merchant_name` | Cleaned merchant label. Used alongside `name` during text matching. |
| `account` | Optional | Mapped to `transactions.account_id` | If unmapped (single-account bank export), Step 2 assigns one target account for the entire file. |
| `category` | Optional | Mapped to `transactions.category_id` | If unmapped, Step 3 is skipped and matching can still backfill history or verify overlap. |
| `external_id` | Optional | `csv_transaction_links.source_key` | Stable source row ID if the export includes one; otherwise deterministic content fingerprinting is used. |

All other CSV columns (e.g., notes, tags, owner, status, running balance, fees) remain unmapped and are ignored cleanly.

### Generic Header Auto-Suggestion

To make setup fast without vendor branding, Step 1 auto-suggests column mappings by matching lowercased, trimmed, punctuation-stripped CSV headers against generic synonym tables (first exact match wins, never mapping the same column twice):

| Logical Field | Generic Header Synonyms |
|---|---|
| `date` | `date`, `transaction date`, `trans date`, `posted date`, `posting date`, `post date` |
| `amount` | `amount`, `transaction amount`, `total` |
| `debit` | `debit`, `outflow`, `withdrawal`, `charge`, `money out` |
| `credit` | `credit`, `inflow`, `deposit`, `payment`, `money in` |
| `name` | `original statement`, `description`, `transaction name`, `memo`, `details`, `statement`, `name` |
| `merchant` | `merchant`, `merchant name`, `payee`, `vendor` |
| `account` | `account`, `account name`, `card`, `account number` |
| `category` | `category`, `category name`, `subcategory`, `type` |
| `external_id` | `id`, `transaction id`, `reference`, `reference id`, `fitid` |

If both `amount` and `debit`/`credit` headers exist, default to single `amount` mode and let the user switch modes. All auto-suggestions are editable before proceeding.

## 3. Date Parsing & Timezone Alignment

### Format Auto-Detection

External CSVs vary across `YYYY-MM-DD`, `MM/DD/YYYY`, `M/D/YYYY`, `DD/MM/YYYY`, `YYYY/MM/DD`, `MMM D, YYYY`, and ISO-8601 timestamps (`2026-03-14T15:04:05Z`).

1. Scan up to the first 500 non-empty date values.
2. Score candidate Go date layouts by parse success rate.
3. Disambiguate `MM/DD/YYYY` vs. `DD/MM/YYYY` by inspecting values where one numeric component exceeds `12`.
4. If ambiguous (every sample row has both month and day `<= 12`), default to `MM/DD/YYYY` (matching USD focus) and show an inline warning banner in Step 1 prompting the user to confirm the detected date format dropdown.
5. **Consistency rule:** Once a layout is selected (auto-detected or user-overridden), every row in the file is parsed with that single layout so `03/04/2026` and `15/04/2026` can never silently flip interpretations mid-file.

### UTC Midnight Normalization

All parsed CSV dates are stored as `YYYY-MM-DDT00:00:00Z`, matching `PlaidProvider.parsePlaidDate` (`internal/sync/providers/plaid.go`).

- **Why this matters for matching:** `FinanceKit` stores exact transaction timestamps (`TIMESTAMPTZ`), so a purchase at `2026-03-14 23:30 CDT` is stored as `2026-03-15T04:30:00Z`. Comparing calendar dates in UTC can therefore exhibit a `±1` day offset even for the exact same transaction. The matcher explicitly gives `Δd = 1` near-perfect date proximity (`0.92`) to absorb UTC boundary shifts alongside next-day bank posting.

## 4. Amount Parsing & Per-Account Sign Polarity Resolution

### Strict Decimal Parsing

Amounts are parsed into `shopspring/decimal` via `parseAmount(raw string) (decimal.Decimal, error)`:

1. Trim whitespace and Unicode spaces.
2. Detect accounting negatives: parenthesized `(123.45)` or trailing minus `123.45-` → negate.
3. Strip leading/trailing currency tokens (`$`, `USD`) and explicit `+`.
4. Strip thousands separators (`,` when followed by 3 digits; reject malformed multi-dot strings like `1.2.3`).
5. Parse with `decimal.NewFromString` and quantize/validate finite values (preserve up to 4 decimal places matching `DECIMAL(100, 4)`, though USD transactions are 2 decimals).
6. In **Debit/Credit mode**, parse both columns as unsigned magnitudes (reject if both are non-zero on the same row with a warning, or compute `credit - debit`):
   - `normalized = +abs(credit)` when credit is populated
   - `normalized = -abs(debit)` when debit is populated

### Budget-Server Sign Convention

Across `budget-server`, **all accounts** (Cash and Credit Cards alike) use cash-flow polarity:

- **Negative (`-`):** Money out — purchases, withdrawals, fees, outgoing transfers.
- **Positive (`+`):** Money in — paychecks, deposits, refunds, interest, credit card payments received.

*(Verified in `PlaidProvider.normalizePlaidTransaction` via `amount.Neg()` and `actions.normalizeFinanceKitTransactions` via `!item.IsCredit` → `amount.Neg()`.)*

### Why Blind `abs(amount)` Matching Fails

Matching `|csv.amount| == |db.amount|` per row is unsafe:

- A `-$50.00` purchase on May 1 and a `+$50.00` refund or reversal at the same merchant on May 3 would share identical `abs(amount)`, same account, similar text, and `Δd = 2` — causing a false match between a charge and its refund.
- Furthermore, when importing historical rows *below the cutoff*, we must know the exact sign to write into `transactions.amount`.

### Per-Account Polarity Resolution (`Normal` vs. `Inverted`)

Instead of matching unsigned magnitudes per row, the server resolves a single sign polarity **per mapped account** (`polarity ∈ {+1, -1}`):

1. **User override wins:** If the user explicitly sets `Normal (+1)` or `Inverted (-1)` for an account, use it unconditionally.
2. **Overlap hypothesis test (existing accounts with `>= 1` DB transaction in `[minCsvDate - 7d, maxCsvDate + 7d]`):**
   - Run a fast probe pass under `polarity = +1` and under `polarity = -1`, counting high-confidence pairs `(exact signed amount, |Δd| <= 3, textSim >= 0.40)`.
   - Let `M_pos` and `M_neg` be those match counts (and `S_pos`, `S_neg` their summed match scores).
   - If `M_pos > M_neg` (or tied with `S_pos > S_neg`): choose `Normal (+1)`.
   - If `M_neg > M_pos` (or tied with `S_neg > S_pos`): choose `Inverted (-1)`.
   - Confidence is `high` when `max(M_pos, M_neg) >= 3` and `max >= 2 * min`; otherwise `low`.
3. **Distribution fallback (existing account with no overlap matches, or brand-new account):**
   - If the target account is `ACCOUNT_TYPE_CREDIT_CARDS` and `> 75%` of non-zero CSV rows are positive while existing `budget` rows (or typical CC spending) are predominantly negative, suggest `Inverted (-1)` with `low` confidence and flag the account with a **Verify sign convention** badge in Step 4.
   - Otherwise default to `Normal (+1)`.
4. **Post-match opposite-sign diagnostic:** After matching with the resolved polarity, if an account still has `>= 2` unmatched CSV rows whose *negated* amount matches an unmatched DB row within `±3` days with `textSim >= 0.60`, attach a non-blocking `SignMismatchWarning` to that account in `ImportPreview` so the user can inspect and flip polarity with one click.

All downstream steps (1-to-1 matching, split-sum detection, and DB insertion) operate strictly on `normalized_amount = raw_amount * polarity`.

## 5. Text Canonicalization (For Matching Only)

Stored display fields (`transaction_name`, `merchant_name`) preserve the CSV's original trimmed casing. For similarity scoring, both CSV text fields and existing DB text fields pass through a deterministic pure normalizer `normalizeText(s string) NormalizedText`:

1. Unicode NFKD decompose and strip combining marks; lowercase.
2. Strip common bank/card boilerplate prefixes and noise patterns:
   - Payment processors: `sq *`, `tst*`, `sp `, `pp*`, `paypal *`, `venmo *`, `aplpay `, `apple.com/bill`, `amzn mktp us*`, `amazon.com*`
   - Bank descriptors: `pos debit`, `pos purchase`, `debit card purchase`, `checkcard`, `ach debit`, `ach credit`, `purchase authorized on mm/dd`, `recurring payment`, `online payment`
   - Store / reference numbers: `#\d+`, `\bstore\s*\d+\b`, `\b\d{4,}\b` (4+ digit store IDs, card last-4s, auth codes)
   - Trailing US state / country tokens when preceded by words: `\b[a-z]{2}\s*(us|usa)?$`
3. Replace non-alphanumeric punctuation with spaces and collapse repeated whitespace.
4. Tokenize on spaces, drop single-character tokens (unless the entire string collapses to empty, in which case retain raw alphanumeric tokens) and generic stopwords (`inc`, `llc`, `corp`, `ltd`, `co`, `the`, `www`, `com`).

Output:
- `canonical`: joined normalized string (used for character trigram Dice similarity).
- `tokens`: deduplicated token set (used for token containment and Jaccard similarity).

## 6. Idempotent Row Fingerprinting (`source_key`)

Every parsed CSV row receives a deterministic `source_key` scoped to its target `account_id` so re-importing the same or overlapping CSV file detects already-imported rows without creating duplicates.

- **Mode A — `external_id` column mapped and non-empty on row:**
  ```
  source_key = "ext:" + sha256_hex(account_id + "|" + trim(external_id))
  ```
- **Mode B — Content fingerprint (when `external_id` is absent):**
  1. Compute base signature:
     ```
     base = account_id + "|" + date_yyyy_mm_dd + "|" + normalized_amount.StringFixed(4) + "|" + canonical_name
     ```
  2. Count identical `base` signatures within the same CSV file in stable row order to assign `occurrence_index` (`0, 1, 2, ...`):
     ```
     source_key = "fp:" + sha256_hex(base + "|" + itoa(occurrence_index))
     ```

### Edge Case: Two Identical Purchases on the Same Day

Suppose a user buys two `$4.75` coffees at the same cafe on `2026-05-10`.

- Row 1 gets `occurrence_index = 0` → `fp:<hash0>`.
- Row 2 gets `occurrence_index = 1` → `fp:<hash1>`.
- Both rows are preserved as distinct transactions on initial import, and re-uploading a CSV containing both rows matches `fp:<hash0>` and `fp:<hash1>` 1-to-1 as `AlreadyImported`.
- **Limitation (documented clearly):** If a user uploads a partial CSV containing only the second coffee later without `external_id`, it hashes as `occurrence_index = 0` and collides with the first link. The cutoff/diff review surfaces `AlreadyImported` rows with an explicit option to override if a legitimate extra duplicate needs importing.
