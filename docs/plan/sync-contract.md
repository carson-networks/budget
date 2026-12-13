# Sync contract

What the app reads, what it sends, and what the server stores. Back to the [overview](README.md).

This file is the source for the proto in phase 3. Phase 2 corrects it against real devices; after phase 3 changes are additive only (phase 4b adds server sync state, raw balance snapshots, orphan reconciliation, and `ResetAccountSync` additively).

## Mapping

The iOS app sends raw Wallet facts; `budget-server` owns budget accounting rules (transaction sign, name fallback, pending/review transitions, balance selection, and balance sign). Account type/subtype on initial `LinkAccount` is already set from the Wallet account kind/name:

| FinanceKit (read on iPhone) | Sent on wire | Stored by `budget-server` |
|---|---|---|
| `Account.liability` | `LinkAccount`: `ACCOUNT_TYPE_CREDIT_CARDS`, `sub_type` `Credit Card` | `accounts.account_type`, `sub_type` |
| `Account.asset` | `LinkAccount`: `ACCOUNT_TYPE_CASH`; `sub_type` `Savings` when `displayName` contains `"savings"` (case-insensitive; phone reports `Savings`), otherwise `Apple Cash` (`Apple\u{00A0}Cash`) | `accounts.account_type`, `sub_type` |
| `displayName` | Account name when the name field in the app is left empty | `accounts.name` |
| `Transaction` (`status == .memo`) | Skipped in `FinanceKitSource`, never sent | — |
| `Transaction` (`authorized`, `pending`, `booked`, `rejected`) | `WalletTransaction`: unsigned positive `amount`, `is_credit` (`.credit`), `description`, `merchant_name`, `merchant_category_code`, `transaction_date`, `posted_date`, `status` | `is_credit == false` → negative amount (money out, matching Plaid); `is_credit == true` → positive; `transaction_name = merchant_name ?? description`; `merchant_category_code` on link row |
| `status` `authorized`, `pending` | `TRANSACTION_STATUS_AUTHORIZED` / `PENDING` | `pending = true`, `needs_review = true` (on insert; `needs_review` untouched on update) |
| `status` `booked` | `TRANSACTION_STATUS_BOOKED` | `pending = false`; `needs_review = true` on insert, untouched on update |
| `status` `rejected` or deleted `UUID` | `TRANSACTION_STATUS_REJECTED` or `deleted_transaction_ids` | Transaction and link row deleted (idempotent no-op if unknown) |
| `AccountBalance` (`available`, `booked`) | `AccountBalanceSnapshot`: optional `available` and `booked` `BalanceEntry` (unsigned positive `amount`, `is_credit`, `as_of`) | `accounts.balance` (ignored when chosen `as_of` is older than `syncs.balance_as_of`). For `ACCOUNT_TYPE_CREDIT_CARDS` (liability): `booked` only (never `available`); `!is_credit` (`.debit`) is positive (amount owed) and `is_credit` is negative. For `ACCOUNT_TYPE_CASH` (asset): `booked` preferred, `available` fallback; `is_credit` is positive and `!is_credit` is negative |
| `creditInformation.creditLimit` | `credit_limit` (unsigned decimal string, liability accounts only) | `accounts.credit_limit` (refused with `InvalidArgument` on cash accounts) |

Rules that hold everywhere:

- Amounts travel as decimal strings. Neither the app nor the server converts money through `Double` / `float64`.
- A category set in the web UI is never changed by a sync.
- An update never clears `needs_review` that a person already cleared, and never re-raises it.
- Only USD accounts are accepted; anything else is refused with `InvalidArgument`.

## Sync run

Every trigger runs the same steps in `SyncEngine` (there is no local outbox and no local token database—`FinanceStore` retains all unacknowledged transaction history behind each link's server-saved `transaction_token`, accounts and balances are read via direct FinanceKit snapshot queries, and `PushChanges` commits changes and tokens together under `sync_version` CAS):

1. Load saved endpoint and API key from `SettingsStoring` (if unconfigured, exit quietly). Read `ListAccounts` from `BudgetAPI` and `accounts()` from `FinanceDataSource`:
   - Stop immediately with a clear state if `ListAccounts` refuses the key (`.unauthenticated`), or quietly as "will retry" on `.unreachable` or `.dataUnavailable` (no separate upfront `GetStatus` round-trip).
   - Learn which FinanceKit accounts are linked and owned by this key, along with each owned link's `AccountSyncState` (`transaction_token`, `sync_version`, `needs_reconcile`), and read current Wallet account metadata (including Apple Card `creditLimit`).
2. For each owned account (skipping any account paused after repeated `InvalidArgument` rejections, or no longer shared in Wallet):
   - Track `expected_sync_version` from `ListAccounts` and advance it from every `PushChangesResponse.sync_version`.
   - Stream `transactionChangeChunks(accountID:since:)` and merge consecutive chunks by transaction ID (a later change wins, and a delete drops any earlier upsert) until at least 500 items are buffered or the stream ends, since FinanceKit can yield one-transaction chunks. Pass the merged upserts (`[WalletTransaction]`, `.memo` already dropped in `FinanceKitSource`) as `upserted` and the merged deletes as `deletedIDs`, split anything over 500 items into batches of at most 500, and call `PushChanges` per batch with `expected_sync_version`. Attach `next_transaction_token` = the last merged chunk's `newToken` only on the final batch (so an interrupted run leaves the server's `transaction_token` at the last flushed chunk boundary and replays idempotently as `unchanged` on the next run).
   - After the transaction loop finishes (whether 0 chunks or many), read `currentBalance(forAccountID:)`, and—when `needs_reconcile` is true on that link—read `transactions(accountID:)` to collect all live non-rejected transaction IDs. Send **one uniform trailing `PushChanges`** carrying `balance_snapshot`, `credit_limit` (liability only), `expected_sync_version`, and (when `needs_reconcile` is true) `reconcile = ReconcileTransactions(present_transaction_ids)`.
   - On the server, `PushChanges` takes `SELECT ... FOR UPDATE` on `financekit_account_links`, checks `expected_sync_version` (`Aborted` on mismatch), applies upserts/deletes/reconcile/balance/credit limit, updates `syncs.last_synced_at`, saves `next_transaction_token` when provided, clears `needs_reconcile` when `reconcile` is applied, and increments `sync_version` in one Postgres transaction.
   - If `PushChanges` returns `Aborted` (another process already advanced this link's `sync_version`), exit that account quietly without error. If FinanceKit rejects a saved token (`.invalidToken`), call `ResetAccountSync(financekit_account_id)` and restart that account once from `nil` (with `needs_reconcile = true`).
3. Every `BudgetAPI` call automatically records a sanitized line in `CallLog` (`call-log.json` in the App Group via `LoggingBudgetAPI`): timestamp, RPC method, duration, outcome, and counts.

Triggers: **Sync Now** (and pull-to-refresh), app becoming active (throttled to 10 seconds), FinanceKit background delivery, and `BGAppRefreshTask` (phase 7).

### Full resync and stray-orphan reconciliation

A full resync calls `ResetAccountSync(financekit_account_id)`, which sets `transaction_token = NULL`, sets `needs_reconcile = TRUE`, and bumps `sync_version` on `financekit_account_links`. On the following sync run:

- All transaction chunks replay from `nil` via normal idempotent `PushChanges` batches, re-inserting any missing rows and updating drifted fields while preserving `category_id` and `needs_review`.
- If the run is interrupted mid-way, already-acknowledged chunks keep their committed `transaction_token`s and `needs_reconcile` stays `TRUE` on the server, so the next run picks up from the committed chunk rather than starting over.
- Once all transaction chunks finish, the trailing `PushChanges` carries `reconcile.present_transaction_ids` (every live non-rejected transaction ID on device for that account). The server deletes any linked transaction on that account not in `present_transaction_ids` (respecting `sync_cutoff_date` when set; see [Ownership](#ownership)) and clears `needs_reconcile = FALSE`.

Legacy proto fields `balance` (4), `full_resync` (6), and `resync_complete` (7) remain in `PushChangesRequest` for `buf breaking` compatibility and are ignored by the server.

## Proto

`proto/financekit/v1/financekit.proto` in budget-server.

```proto
syntax = "proto3";
package financekit.v1;

import "account/v1/account.proto";
import "google/protobuf/timestamp.proto";

service FinanceKitService {
  // Checks the key. Returns who the key is and what the server supports.
  rpc GetStatus(GetStatusRequest) returns (GetStatusResponse);
  // FinanceKit-type accounts only, with their links and owners.
  rpc ListAccounts(ListAccountsRequest) returns (ListAccountsResponse);
  // Creates a budget account for a Wallet account, or takes over an existing link.
  rpc LinkAccount(LinkAccountRequest) returns (LinkAccountResponse);
  // Removes this key's link. The budget account and its transactions are kept.
  rpc UnlinkAccount(UnlinkAccountRequest) returns (UnlinkAccountResponse);
  // One atomic, idempotent batch of changes for one account.
  rpc PushChanges(PushChangesRequest) returns (PushChangesResponse);
}

message GetStatusRequest {}
message GetStatusResponse {
  string key_name = 1;
  string server_version = 2;
}

message LinkedAccount {
  account.v1.Account account = 1;
  repeated string financekit_account_ids = 2;
  string owner_key_name = 3;
  bool owned_by_caller = 4;
}
message ListAccountsRequest {}
message ListAccountsResponse { repeated LinkedAccount accounts = 1; }

message LinkAccountRequest {
  string financekit_account_id = 1;
  oneof target {
    NewAccount new_account = 2;
    string existing_account_id = 3;   // must be FinanceKit-type
  }
  bool take_over = 4;                 // required when another key owns the account
}
message NewAccount {
  string name = 1;
  account.v1.AccountType type = 2;
  string sub_type = 3;
  string currency_code = 4;
  string institution_name = 5;
}
message LinkAccountResponse { string account_id = 1; }

message UnlinkAccountRequest { string financekit_account_id = 1; }
message UnlinkAccountResponse {}

enum TransactionStatus {
  TRANSACTION_STATUS_UNSPECIFIED = 0;
  TRANSACTION_STATUS_AUTHORIZED = 1;
  TRANSACTION_STATUS_PENDING = 2;
  TRANSACTION_STATUS_BOOKED = 3;
  TRANSACTION_STATUS_REJECTED = 4;
}

message WalletTransaction {
  string id = 1;                      // FinanceKit Transaction.id; the idempotency key
  string amount = 2;                  // decimal string, always positive
  bool is_credit = 3;
  string description = 4;
  optional string merchant_name = 5;
  optional int32 merchant_category_code = 6;
  google.protobuf.Timestamp transaction_date = 7;
  optional google.protobuf.Timestamp posted_date = 8;
  TransactionStatus status = 9;
}

message WalletBalance {
  string amount = 1;                  // legacy; ignored in favour of balance_snapshot
  google.protobuf.Timestamp as_of = 2;
}

message PushChangesRequest {
  string financekit_account_id = 1;
  repeated WalletTransaction upserted_transactions = 2;
  repeated string deleted_transaction_ids = 3;
  optional WalletBalance balance = 4; // legacy; ignored in favour of balance_snapshot
  optional string credit_limit = 5;
  bool full_resync = 6;               // legacy; ignored
  bool resync_complete = 7;           // legacy; ignored
}
message PushChangesResponse {
  int32 inserted = 1;
  int32 updated = 2;
  int32 deleted = 3;
  int32 unchanged = 4;
}
```

Added additively in phase 4b (`P4b-S1`):

```proto
message AccountSyncState {
  string financekit_account_id = 1;
  optional bytes transaction_token = 2;
  int64 sync_version = 3;
  bool needs_reconcile = 4;
}

message BalanceEntry {
  string amount = 1;                  // decimal string, always positive
  bool is_credit = 2;
  google.protobuf.Timestamp as_of = 3;
}

message AccountBalanceSnapshot {
  optional BalanceEntry available = 1;
  optional BalanceEntry booked = 2;
}

message ReconcileTransactions {
  repeated string present_transaction_ids = 1;
}

// on LinkedAccount
repeated AccountSyncState sync_states = 5; // populated only for links owned by caller

// on PushChangesRequest (fields 4 balance, 6 full_resync and 7 resync_complete remain for buf breaking compatibility and are ignored)
optional int64 expected_sync_version = 8;
optional bytes next_transaction_token = 9;
optional AccountBalanceSnapshot balance_snapshot = 10;
optional ReconcileTransactions reconcile = 11;

// on PushChangesResponse
int64 sync_version = 5;

// on FinanceKitService
rpc ResetAccountSync(ResetAccountSyncRequest) returns (ResetAccountSyncResponse);

message ResetAccountSyncRequest {
  string financekit_account_id = 1;
}
message ResetAccountSyncResponse {
  int64 sync_version = 1;
}
```

Additions to existing protos (already added in phase 3):

```proto
// account/v1/account.proto
enum AccountIntegration {
  ACCOUNT_INTEGRATION_UNSPECIFIED = 0;
  ACCOUNT_INTEGRATION_MANUAL = 1;
  ACCOUNT_INTEGRATION_PLAID = 2;
  ACCOUNT_INTEGRATION_FINANCEKIT = 3;
}
// on Account
AccountIntegration integration = 8;
optional google.protobuf.Timestamp last_synced_at = 9;
optional string credit_limit = 10;

// transaction/v1/transaction.proto, on Transaction
bool pending = 10;
```

## Errors

| Case | Code |
|---|---|
| Missing, unknown or revoked key | `Unauthenticated` |
| Unknown `financekit_account_id` in `PushChanges`, `UnlinkAccount` or `ResetAccountSync` | `NotFound` |
| Account owned by another key, without `take_over` | `FailedPrecondition` |
| `existing_account_id` is manual or Plaid | `FailedPrecondition` |
| Stale `expected_sync_version` (another sync already advanced this link) | `Aborted` |
| Non-USD account, bad decimal, missing required field, credit limit on cash account, more than 500 transactions | `InvalidArgument` |

The app treats `Unauthenticated` as "fix settings", `NotFound` as stop syncing that account (the account or link was removed on the server), `Aborted` as exit that account quietly (another sync already committed newer state), and anything else as "retry later".

## Tables

```sql
CREATE TABLE api_keys (
    id           UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    name         TEXT NOT NULL,
    key_hash     BYTEA NOT NULL UNIQUE,     -- sha256
    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_used_at TIMESTAMPTZ,
    revoked_at   TIMESTAMPTZ
);

CREATE TABLE financekit_account_links (
    financekit_account_id UUID PRIMARY KEY,
    account_id            UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    api_key_id            UUID NOT NULL REFERENCES api_keys(id),
    institution_name      TEXT NOT NULL,
    created_at            TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    -- phase 4b (migration 000011, which also drops unused resync_started_at):
    transaction_token     BYTEA,
    sync_version          BIGINT NOT NULL DEFAULT 0,
    needs_reconcile       BOOLEAN NOT NULL DEFAULT FALSE
    -- phase 9 ("IDs differ" take-over): sync_cutoff_date TIMESTAMPTZ
);
CREATE INDEX idx_financekit_account_links_account_id ON financekit_account_links(account_id);

CREATE TABLE financekit_transaction_links (
    financekit_transaction_id UUID PRIMARY KEY,
    transaction_id            UUID NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
    account_id                UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    merchant_category_code    INTEGER,
    created_at                TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at                TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_financekit_transaction_links_transaction_id ON financekit_transaction_links(transaction_id);
CREATE INDEX idx_financekit_transaction_links_account_id ON financekit_transaction_links(account_id);

ALTER TABLE transactions ADD COLUMN pending BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE accounts     ADD COLUMN credit_limit DECIMAL(100,4);
ALTER TABLE syncs        ADD COLUMN last_synced_at TIMESTAMPTZ;
ALTER TABLE syncs        ADD COLUMN balance_as_of TIMESTAMPTZ;
```

Each is added in the phase that first uses it; migration numbers start at `000009` (confirm the next free number).

## Ownership

- The key that links an account owns it. Only the owner may `PushChanges` or `ResetAccountSync` for it.
- Another phone that sees the same Wallet account calls `LinkAccount` with `existing_account_id` and `take_over = true`. The owner changes; if that phone's FinanceKit account ID differs, a second link row is added for the same budget account.
- Revoking a key leaves its links in place; any other key may then take them over without `take_over`.

Phase 2 confirmed that `Account.id`, `Balance.id` and `Transaction.id` are per-device and differ across phones for the same shared account (Apple Card and Savings). Therefore the single-owner rule stays, lifting single-owner is dropped, and take-over uses a 14-day cutover watermark (`sync_cutoff_date` in `P9-S1`):

- When `LinkAccount` links a new `financekit_account_id` onto an existing FinanceKit account that has already synced (`syncs.last_synced_at IS NOT NULL`), the server sets `sync_cutoff_date = syncs.last_synced_at - INTERVAL '14 days'` on the new link row (brand-new or never-synced accounts leave `sync_cutoff_date = NULL`).
- When `PushChanges` runs on a link with `sync_cutoff_date` set:
  - Booked transactions older than `sync_cutoff_date` are skipped (`unchanged`), leaving settled historical rows, categories, and manual edits/deletions untouched.
  - Transactions `>= sync_cutoff_date` (or still pending) with no link for the caller's `financekit_transaction_id` first attempt to match an unclaimed `financekit_transaction_links` row from another key on the same `account_id` with the same `(amount, DATE(transaction_date), transaction_name)`; a match re-keys that link row to the new `financekit_transaction_id` (preserving `transaction_id`, `category_id`, and `needs_review`), and otherwise inserts a new transaction.
  - Stray-orphan deletion (`reconcile`) only considers linked transactions with `transaction_date >= sync_cutoff_date`, so pre-cutover history is never deleted.

## Phone test results

Filled in by P2-H1, recorded here by P2-A1.

| Question | Answer |
|---|---|
| Apple Card balance: which of `available` / `booked` is the amount owed, and its `creditDebitIndicator` | `booked` is the amount owed (matches Wallet) with `.debit`; `available` is remaining available credit (`creditLimit - booked`), also `.debit`. Both sum to `creditLimit`. |
| Cash and Savings balance matches Wallet | Yes; `available` and `booked` are equal with `.credit`. |
| A purchase is `.debit` on both asset and liability accounts | Yes (`pointOfSale`, `withdrawal`, `unknown`, debit `adjustment` are `.debit`; `billPayment`, `refund`, `deposit`, `interest`, `transfer`, credit `adjustment` are `.credit`). |
| A pending charge keeps its `id` when it books (arrives as an update, not delete + insert) | Yes; verified on Apple Card (`pending` → `booked` on the same `Transaction.id`, populating `postedDate`). |
| A rejected or reversed charge arrives as a `rejected` update, a deleted change, or both | |
| `creditInformation.creditLimit` is populated for Apple Card | Yes, matches Wallet (`nil` on Apple Cash and Savings). |
| Same shared account on two phones: `Account.id` equal? | No (0 of 3 accounts matched across two phones). |
| Same shared account on two phones: `Transaction.id` equal? | No (0 of 5,106 shared Apple Card and Savings transactions matched IDs across two phones). |
| Background delivery wake times over 48 hours at `hourly` | About on time at `hourly`. |
| Extension can read FinanceKit and reach the network while the phone is locked | Yes (wake log reads succeeded on schedule). |
| Server reachable from the phone on Wi-Fi, on cellular, and over VPN in the background | Yes on all (depends on network/VPN setup). |
