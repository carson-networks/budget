# 05 — Web UI Wizard & Frontend Architecture

Frontend architecture, Mantine v8 (`@mantine/core ^8.3.18`) component layout, state ownership (`spec/arch.md`), and testing strategy for the generic CSV import wizard in `budget`.

## 1. Routes, Entry Points & Copy Rules

- **Dedicated route:** `/import` registered under `AppShell` in `src/App.tsx`.
- **Entry points:**
  - **Import CSV** `Button` (`variant="default"`) in `TransactionsView` header actions.
  - **Import CSV** `Menu.Item` in `AddAccountMenu` (`AccountsView`) for users starting from Accounts.
  - **Import history** `Drawer` trigger in `/import` header to inspect past batches and trigger one-click **Undo import** (`RollbackImportBatch`).
- **Brand-free copy:** All headings, labels, placeholders, and help text are strictly generic (`"Import transactions"`, `"Upload CSV file"`, `"Map columns"`, `"Original statement / Description"`, `"Merchant"`). No third-party app names appear anywhere in the UI.

## 2. Five-Step Wizard Flow (`Stepper`)

Built with Mantine's `Stepper` inside `ViewShell`, following Mantine design guidelines (one `filled` primary action per step, `variant="default"` for secondary actions, bordered `Paper`/`SectionCard` surfaces, semantic color only for diff gutters, warnings, and errors).

### Step 1 — Upload & Map Columns

- **File selection:** Bordered drop target wrapping Mantine `FileButton` (`accept=".csv,text/csv"`) plus native HTML5 drag-and-drop handlers (no extra dropzone package required). Shows filename, file size, detected row count, and a `Replace file` button.
- **Format controls (collapsible `Paper` bar):** Delimiter `Select` (`Comma`, `Semicolon`, `Tab`), `Header row` `NumberInput`, `Date format` `Select` (`Auto-detect` + explicit formats; shows yellow `Alert` if auto-detection was ambiguous), and `Amount mode` `SegmentedControl` (`Single amount column` | `Separate debit & credit`).
- **Column mapping grid:** Two-column grid mapping logical fields (`Date *`, `Amount *` or `Debit *` + `Credit *`, `Description / Statement *`, `Merchant`, `Account`, `Category`, `Reference ID`) to CSV column `Select` dropdowns, pre-filled by `columnHeuristics.ts`. Unmapped columns remain unused.
- **Live sample preview:** Compact `Table` of the first 5 parsed rows showing normalized Date, Amount, Description, Merchant, Account, and Category side-by-side, plus a count of any client-detected row parse warnings.

### Step 2 — Map Accounts

- **Multi-account CSV (Account column mapped):** One row per distinct CSV account name showing row count and date range (`2022-01-04 – 2026-12-22`), paired with:
  - Action `Select` (searchable) listing existing `budget` accounts (auto-suggested by normalized name match), plus a **`Skip account`** option.
  - Inline **`+ New account`** `Button` (`variant="default"`) that opens `CreateManualAccountModal` pre-populated with the CSV account name; upon creation, auto-selects the new account ID for that CSV row.
- **Single-account CSV (Account column unmapped):** Single target account `Select` + **`+ New account`** button applying to the whole file.
- **Manual account balance mode:** When mapped to a `Manual` account, show an inline `Select` (`Keep current balance` [default] | `Update balance by imported total`). Hidden for `Plaid` and `FinanceKit` accounts (with a subtle caption noting live synced balances are preserved).

### Step 3 — Map Categories

*(Automatically skipped in the stepper if the `Category` column was not mapped in Step 1.)*

- One row per distinct CSV category name (sorted by row count descending so the highest-impact categories sit at the top), showing transaction count and net sign hint (`Mostly expenses` / `Mostly income`):
  - Action `Select` (searchable, grouped by parent category) listing all non-disabled child categories from `categoryQueries.list()`, auto-suggested by normalized name match.
  - Explicit special options at the top of the dropdown: **`Leave uncategorized`** and **`Skip transactions`** (for transfers, hidden items, or balance adjustments).
  - Inline **`+ New category`** `Button` (`variant="default"`) opening `CreateCategoryModal` pre-populated with the CSV category name and inferred `Income`/`Expense` kind; upon creation, auto-selects the new child category.
- Bulk helper toolbar: `"Leave remaining unmapped as uncategorized"` and `"Skip unmapped"` quick actions so users with 50+ source categories are never blocked.

### Step 4 — Review & Cutoff (Git-Diff Timeline)

Entering Step 4 triggers `csvImportMutations.preview` (`PreviewImport`).

- **Top control bar (`Paper`):**
  - **Account selector** (`Tabs` or horizontal `SegmentedControl` / dropdown when `> 5` accounts), each badge showing needs-attention count if `> 0`.
  - **Already-categorized policy:** `SegmentedControl` (`Keep existing` [default] | `Overwrite from CSV`) — switching updates diff rows immediately (and triggers preview refresh or pure client re-derivation of conflict entries).
  - **Filter chips:** `All`, `Needs attention (N)`, `Matched (N)`, `History +Import (N)`, `Skipped (N)`, `Existing only (N)`.
- **Per-account status strip:**
  - Resolved sign polarity indicator + **`Flip signs`** toggle (`Expenses negative` / `Inverted`), showing amber `Alert` if `polarityConfidence === "LOW"` or `signMismatchWarning === true`. Toggling re-runs `PreviewImport` for authoritative server re-matching.
  - Active cutoff date display with **`Reset cutoff`** button and a date input override.
- **Git-Diff Timeline (`ScrollArea` + windowed rendering):**
  - Renders sequential rows as designed in [03 — Cutoff & diff review](03-cutoff-and-diff-review.md#3-git-diff-timeline-representation).
  - **Cutoff divider:** Full-width `Divider` with label (`Cutoff: 2026-10-01 — 412 older rows will be imported`). Every row's overflow menu (`ActionIcon`) includes **`Move cutoff here`**.
  - **Collapsible History block:** When `history_import > 25`, the history section below the cutoff renders the first 10 rows and collapses the remainder behind an expandable bar (`Show all 412 historical transactions`) with windowed rendering so even 10,000-row imports scroll at 60 fps.
  - **Row actions:**
    - Medium-confidence match: `Accept` / `Unmatch` buttons.
    - Category conflict: inline override `Select` (`Keep existing`, `Use CSV category`, or pick category).
    - Overlap unmatched CSV: `Import` toggle + `Link…` button opening `ManualPairModal` (lists unmatched existing DB rows on that account within `±14` days).
    - Split group card: radio choices (`Keep existing + apply category` with category `Select` | `Skip all` | `Import split rows` with synced-account warning).

### Step 5 — Summary & Commit

- Per-account summary `Table` showing exact counts: `To Insert (History/Opt-in)`, `To Update (Matched)`, `Unchanged`, `Skipped`, and `Balance Impact` (`"Unchanged (Synced)"` or manual delta).
- Clear warning callout if any `Needs attention` items remain unresolved (non-blocking — confirms they will use their displayed default actions).
- Primary `filled` **`Import transactions`** button calling `csvImportMutations.commit`:
  - If server returns `CodeAborted` (`state_hash` mismatch because a background Plaid/FinanceKit sync finished mid-review), show an `Alert` with a one-click **`Refresh preview`** button that preserves all mappings and valid overrides.
- **Completion screen:** Summary counts, link to `/transactions` (and `/budget`), **`Start another import`**, and **`Undo this import`** (`RollbackImportBatch` with confirmation modal).

## 3. State Ownership (`spec/arch.md` Compliance)

Strictly follows split ownership so server state never leaks into Zustand:

| State | Owner | Location |
|---|---|---|
| Existing accounts & categories | TanStack Query | `accountQueries.list()`, `categoryQueries.list()` (existing) |
| Import batch history | TanStack Query | `csvImportQueries.batches()` in `src/queries/csvImport.ts` |
| Preview, Commit, Rollback RPCs | TanStack Query (`useMutation`) | `csvImportMutations.{preview, commit, rollback}` in `src/queries/csvImport.ts` |
| Wizard draft (current step, `File`, column/account/category mappings, active account tab, diff filter, compact row/split/cutoff overrides) | Focused client state (`useReducer` in wizard root or small `useCsvImportDraftStore` Zustand store, reset on unmount/completion) | `src/components/Import/importDraft.ts` |
| Modal open flags, manual-pair search text | Local `useState` | Respective modal components |

### Cache Invalidation (`src/queries/csvImport.ts`)

Both `csvImportMutations.commit` and `csvImportMutations.rollback` use:

```ts
...invalidatesOnSettled(
  transactionQueries.all(),
  accountQueries.all(),
  budgetQueries.all(),
  csvImportQueries.all(),
)
```

Refreshing `transactionQueries.all()` refreshes transaction lists and monthly totals; `accountQueries.all()` refreshes any adjusted manual account balances; `budgetQueries.all()` refreshes budget views; `csvImportQueries.all()` updates the import history drawer.

### Wire Boundary (`src/connectRPC/` & `src/models/`)

- Add `csvImportClient` singleton in `src/connectRPC/connect.ts` and wire re-exports in `src/connectRPC/types.ts`.
- Create `src/models/csvImport.ts` owning all UI-facing domain types (`ImportPreview`, `AccountImportPreview`, `TimelineEntry`, `ImportBatch`, etc.) and `map*` wire→model mappers.
- Components and hooks import only from `src/models/` and `src/queries/` — never `connectRPC/gen/`.

## 4. Component & Pure Module Layout

Keeping components small and focused (`.agents/best-practices.md` — avoid mega-components):

```
src/
  models/
    csvImport.ts                      # UI types + wire→model mappers
    csvImport.test.ts
  queries/
    csvImport.ts                      # csvImportQueries + csvImportMutations
    csvImport.test.tsx
  components/Import/
    ImportView.tsx                    # Thin ViewShell + Stepper orchestrator
    importDraft.ts                    # Pure reducer & draft types (step, mappings, overrides)
    importDraft.test.ts
    csvParser.ts                      # Pure client RFC 4180 sampler + distinct value extractor
    csvParser.test.ts
    columnHeuristics.ts               # Pure generic header synonym matcher & date detector
    columnHeuristics.test.ts
    mappingSuggestions.ts             # Pure account/category fuzzy pre-matching
    mappingSuggestions.test.ts
    buildDiffView.ts                  # Pure derivation of filtered entries, counts & effective decisions
    buildDiffView.test.ts
    UploadColumnsStep/
      UploadColumnsStep.tsx
      ColumnMappingGrid.tsx
      SamplePreviewTable.tsx
    AccountMappingStep/
      AccountMappingStep.tsx
    CategoryMappingStep/
      CategoryMappingStep.tsx
    ReviewDiffStep/
      ReviewDiffStep.tsx
      AccountDiffHeader.tsx
      DiffTimelineList.tsx
      DiffRow.tsx
      SplitGroupCard.tsx
      CutoffDivider.tsx
      ManualPairModal.tsx
    CommitSummaryStep/
      CommitSummaryStep.tsx
    ImportHistoryDrawer/
      ImportHistoryDrawer.tsx
```

## 5. Testing Strategy

- **Pure modules (`csvParser`, `columnHeuristics`, `mappingSuggestions`, `importDraft`, `buildDiffView`, `models/csvImport`):** Plain Vitest unit tests (no DOM/providers) covering quoted commas, BOMs, CRLF, debit/credit columns, ambiguous dates, cutoff shifting, overwrite toggle derivation, and override serialization.
- **Query module (`src/queries/csvImport.test.tsx`):** Mock `../connectRPC/connect.js`, execute `preview` / `commit` / `rollback` / `batches` through `createTestQueryClient()`, assert exact RPC request shapes and `isInvalidated` on `transactions`, `accounts`, `budgets`, and `csvImport` roots.
- **Components (`*.test.tsx`):** Render with `renderWithProviders`, mock `connectRPC/connect.js` via `vi.hoisted`, verify step transitions, inline account/category creation updating the selected mapping, cutoff movement updating history counts, `CodeAborted` refresh handling, and rollback confirmation without over-testing internal presentation details.
- **Responsive check:** Verify all 5 steps at desktop width and `390px` mobile width in both light and dark color schemes (diff rows stack DB vs. CSV vertically on small screens with zero horizontal page overflow).
