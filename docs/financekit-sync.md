# FinanceKit Sync

Protocol, auth, mapping rules, and ownership for syncing Apple Card, Apple Cash, and Apple Savings from iOS FinanceKit to `budget-server` and displaying them in `budget`.

```
iPhone (OpenPersonalFinance + Delivery ext) ──HTTPS Connect (Bearer)──► budget-server (FinanceKitService) ──► Postgres
```

Data flows strictly phone → server.

## Decisions

### 1. Dedicated `FinanceKitService` and bearer API keys

- `proto/financekit/v1/financekit.proto` exposes dedicated RPCs (`GetStatus`, `ListAccounts`, `LinkAccount`, `UnlinkAccount`, `PushChanges`, `ResetAccountSync`) scoped exclusively to `SyncType_FinanceKit` accounts.
- `api/connect.go` mounts `FinanceKitService` on a separate Connect server wrapped with `NewAuthInterceptor`; existing web RPCs remain unwrapped.
- `api_keys` stores one named key per phone with SHA-256 `key_hash` (shown once on creation, revocable via `APIKeyService` on the web `/api-keys` page).
- FinanceKit accounts are created only via `LinkAccount` from the iOS app. The web **Add account** menu shows an informational **Apple Card, Cash or Savings** call-out with the instance's `/api` URL.

### 2. Server-owned budget mapping and raw Wallet wire types

The iOS client sends raw Wallet facts using decimal strings (never `Double`/`float64`); `budget-server` (`internal/operator/actions/financekit_normalize.go`) owns accounting semantics:

| Wallet fact | Wire shape | Stored in `budget-server` |
|---|---|---|
| `Account.liability` | `LinkAccount`: `ACCOUNT_TYPE_CREDIT_CARDS`, `sub_type: "Credit Card"` | `accounts.account_type`, `sub_type` |
| `Account.asset` | `LinkAccount`: `ACCOUNT_TYPE_CASH`, `sub_type: "Savings"` if name contains `"savings"` else `"Apple Cash"` | `accounts.account_type`, `sub_type` |
| `Transaction` (`.memo`) | Dropped on device (`FinanceKitSource`) | — |
| `Transaction` (non-memo) | Unsigned positive `amount`, `is_credit`, `description`, `merchant_name`, `merchant_category_code`, `transaction_date`, `status` | `!is_credit` → negative amount (money out); `name = merchant_name ?? description`; `mcc` on link row |
| `authorized` / `pending` | `TRANSACTION_STATUS_AUTHORIZED` / `PENDING` | `pending = true`; `needs_review = true` on insert only |
| `booked` | `TRANSACTION_STATUS_BOOKED` | `pending = false`; `needs_review = true` on insert only |
| `rejected` / deleted ID | `TRANSACTION_STATUS_REJECTED` / `deleted_transaction_ids` | Transaction + link row deleted (idempotent) |
| `AccountBalanceSnapshot` | Optional `available` and `booked` (`amount`, `is_credit`, `as_of`) | **Credit cards:** `booked` only (`!is_credit` positive owed, `is_credit` negative). **Cash/Savings:** `booked` preferred then `available` (`is_credit` positive, `!is_credit` negative). Ignored if `as_of < syncs.balance_as_of`. |
| `creditLimit` | Unsigned decimal string (liability only) | `accounts.credit_limit` (`InvalidArgument` on cash accounts) |

- Only `USD` accounts are accepted (`InvalidArgument` otherwise).
- User-assigned `category_id` and cleared `needs_review` are never overwritten by sync.

### 3. Server-side tokens, `sync_version` CAS, and stateless reconciliation

- Link tables mirror Plaid (`financekit_account_links`, `financekit_transaction_links`) so writes are idempotent upserts keyed on FinanceKit UUIDs.
- `financekit_account_links` stores `transaction_token`, `sync_version`, and `needs_reconcile` so there is no local token DB or outbox on iOS:
  - `ListAccounts` returns `AccountSyncState` only for links owned by the calling API key.
  - `PushChanges` locks the link row (`SELECT ... FOR UPDATE`), checks `expected_sync_version` (`Aborted` on mismatch), enforces `<= 500` transactions per batch, runs `SyncPlanner` + `Executor`, commits `next_transaction_token` (when provided), clears `needs_reconcile` (when `reconcile` is applied), bumps `sync_version`, and updates `syncs.last_synced_at` in one Postgres transaction.
  - Full resync calls `ResetAccountSync` (`transaction_token = NULL`, `needs_reconcile = TRUE`, bump `sync_version`), replays chunks idempotently, and sends `reconcile.present_transaction_ids` on the trailing push to remove orphaned rows.
- Legacy proto fields on `PushChangesRequest` (`balance = 4`, `full_resync = 6`, `resync_complete = 7`) remain for `buf breaking` compatibility and are ignored.

### 4. Single-owner links and 14-day take-over cutover (`sync_cutoff_date`)

Device testing proved FinanceKit generates independent `Account.id`, `Balance.id`, and `Transaction.id` per device even for shared Apple Card/Savings accounts.

- **Single owner per account:** Only the owning API key may `PushChanges` or `ResetAccountSync`. Taking over an active owner's account requires `LinkAccount` with `existing_account_id` and `take_over = true` (revoked owners can be claimed without `take_over`).
- **14-day overlap watermark:** Linking a new `financekit_account_id` onto an existing, previously synced account sets `sync_cutoff_date = syncs.last_synced_at - 14 days` on the new link row (kept permanently for future resyncs). `financekit_transaction_links.financekit_account_id` tracks which link owns each transaction link.
- When `sync_cutoff_date` is set on `PushChanges`:
  1. Unlinked booked transactions with `transaction_date < sync_cutoff_date` are skipped (`unchanged`), leaving historical rows, categories, and manual deletions untouched.
  2. Unlinked transactions `>= sync_cutoff_date` (or still pending) first try to claim an unclaimed `financekit_transaction_links` row from another link on the same account matching `(amount, UTC calendar date, name)`. A match re-keys the link in place (preserving `transaction_id`, `category_id`, and `needs_review`) and applies any pending → booked updates; otherwise a new transaction is inserted.
  3. Orphan reconciliation (`reconcile`) never deletes linked transactions dated before `sync_cutoff_date`.

### 5. Verified FinanceKit device facts

Confirmed on physical iPhones and relied on by the contract above:

| Fact | Observed behavior |
|---|---|
| Apple Card balances | `booked` is amount owed (`.debit`); `available` is remaining credit (`creditLimit - booked`, `.debit`). |
| Apple Cash / Savings balances | `available` and `booked` match Wallet with `.credit`. |
| Transaction signs | Purchases/withdrawals are `.debit`; payments/refunds/deposits/interest are `.credit` on both asset and liability accounts. |
| Pending → booked | Same `Transaction.id` arrives as an update with `postedDate` populated. |
| Credit limit | `creditInformation.creditLimit` is set on Apple Card and `nil` on Cash/Savings. |
| Shared accounts across phones | 0% UUID overlap on `Account.id` and `Transaction.id` across devices. |
| Background delivery | Wakes roughly on schedule at `hourly` and can read FinanceKit + reach the server while locked. |

### 6. Web UI integration

- `AccountIntegration.FinanceKit` renders as `"Apple Wallet"` with `Last synced` (`"Never"` before first sync) and a 48-hour stale warning (`isFinanceKitSyncStale`).
- Credit card rows display `Limit` and `Available` (`creditLimit - balance`).
- `EditAccountModal` makes `startingBalance` read-only for synced accounts; deleting an account cascades its links so it returns to **Not Added** in the iOS app.
- Pending transactions show a `Pending` badge in transaction tables (shared with Plaid).
