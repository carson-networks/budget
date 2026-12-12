# Phase 9: hardening

[Overview](README.md) · [Working rules](working-rules.md) · [Sync contract](sync-contract.md) · Previous: [Phase 8b](phase-8b-sync-planner.md) · Next: [Follow-ups](phase-11-follow-ups.md)

Read the working rules before starting any task here.

**Depends on:** Phases 6, 7, 8 and 8b. See [Parallel work](README.md#parallel-work).

**Outcome:** every Apple account on every phone syncs in the background for a week with no duplicates and no manual steps, taking over an account on another/new phone safely preserves historical data via a 14-day cutover watermark, and a failure is noticed.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [x] | P9-S1 | Safe account take-over via `sync_cutoff_date` | budget-server, budget | Agent |
| [x] | P9-A1 | App edge cases | budget | Agent |
| [-] | P9-X1 | Operations *(skipped — not needed)* | infra-prod, budget-stack | Agent |
| [-] | P9-H1 | Go live on all accounts and phones *(skipped — not needed)* | — | Human |
| [x] | — | Exit check passed | — | Human |

## Tasks

### P9-S1 Safe account take-over via `sync_cutoff_date`

Phase 2 confirmed that `Account.id`, `Balance.id`, and `Transaction.id` differ across phones for the same shared account. Keep the single-owner rule and make phone switches / take-overs safe without re-matching years of settled history:

- Migration in `budget-server`: `ALTER TABLE financekit_account_links ADD COLUMN sync_cutoff_date TIMESTAMPTZ;`
- `LinkAccount` (`financekit_link_account.go`): when creating a new `financekit_account_links` row on an existing FinanceKit account (`existing_account_id`) that has already synced (`syncs.last_synced_at IS NOT NULL`), set `sync_cutoff_date = syncs.last_synced_at - INTERVAL '14 days'` on the new link row (brand-new or never-synced accounts keep `sync_cutoff_date = NULL`).
- `PushChanges` when `link.sync_cutoff_date` is non-null:
  - **Skip pre-cutover history:** any incoming booked transaction (`TRANSACTION_STATUS_BOOKED`) with `transaction_date < sync_cutoff_date` and no existing link for this `financekit_transaction_id` is skipped and counted as `unchanged`—never touching or resurrecting historical rows, categories, or manual edits/deletions.
  - **14-day overlap re-key:** any incoming transaction with `transaction_date >= sync_cutoff_date` (or pending/authorized) that has no link for this `financekit_transaction_id` first checks for an unclaimed `financekit_transaction_links` row on the same `account_id` created by a different link/key with matching `(amount, DATE(transaction_date), transaction_name)`; if found, re-key that `financekit_transaction_links` row to the new `financekit_transaction_id` (preserving `transaction_id`, `category_id`, and `needs_review`, and applying any pending → booked field updates), and otherwise insert a new transaction.
  - **Cutover-scoped orphan reconcile:** when `reconcile` runs on a link with `sync_cutoff_date`, only delete orphaned linked transactions with `transaction_date >= sync_cutoff_date`, leaving pre-cutover rows untouched. Keep `sync_cutoff_date` permanently on the link so later **Full Resync** runs on the new phone remain safe.
- App (`AccountsModel`): after **Add to Budget**, **Take Over** or **Link to Existing** succeeds, reload the rows and return, then sync just that account in the background through `SyncStatusModel.syncAccount(financeKitAccountID:)` so the first full-history sync shows row and toolbar progress and reports its result.

Acceptance: server tests covering take-over with completely different FinanceKit UUIDs (years-old booked rows and manually deleted old rows untouched, 14-day overlap rows re-keyed preserving categories, pending → booked across take-over settling in place, two identical charges on the same day staying two, and subsequent `ResetAccountSync` + `reconcile` keeping pre-cutover rows intact); `AccountsModelTests` confirming take-over triggers a sync.

### P9-A1 App edge cases

- Wallet access revoked, or one account removed from sharing: detected at the next run (`source.accounts()` missing a server-owned link, or `.notAuthorized`), shown as a state on the row and a banner with a link to Settings → Privacy → Wallet. No `PushChanges` call is made for an account that is no longer readable.
- Endpoint or key changed in Settings: if `GetStatus` returns a different server version/host or key name than previously saved, ask whether to clear local diagnostic/pause state (`CallLog` and pause state in `Storage`; sync tokens are already scoped per server and key on `budget-server`).
- A key revoked on the server: every trigger stops immediately when `ListAccounts` returns `.unauthenticated` and surfaces the global banner on the Accounts tab.
- Repeated `InvalidArgument`: an account whose `PushChanges` batch is refused with `InvalidArgument` on three consecutive runs records that failure in a small atomic JSON pause-state store (`pause-state.json` in `Storage`), reports it on the account row, and pauses automatic pushes for that account until **Sync Now**, **Full Resync**, or an app update clears it, without blocking remaining accounts.
- Clock and time zone: transaction dates are sent as instants; add a test that a purchase near midnight lands in the same month the web UI shows for it.
- Accessibility, privacy and iOS 27 layout pass on every screen: Dynamic Type, VoiceOver labels on status rows, dark mode, resizable window widths (iPad multitasking / iPhone Mirroring), `.appearsActive` / toolbar visibility priority, and `.privacySensitive()` redaction in the App Switcher snapshot.

Acceptance: `SyncEngine` and `Features` model tests for each case above.

### P9-X1 Operations

- An alert when no FinanceKit account has synced in 48 hours, using whatever the `uptime` stack in infra-prod already supports (a SQL or HTTP check against `last_synced_at`); if that needs a new unauthenticated endpoint, stop and ask.
- Confirm the Postgres backup covers the new tables (they are in the same database, so this should be a check, not a change).
- budget-stack and infra-prod READMEs: key rotation (create new, paste into the app, revoke old) and what a phone replacement involves (confirming the key restored from an encrypted backup or issuing a new one, re-granting FinanceKit access, and taking over each account—automatically protected by `sync_cutoff_date`).

### P9-H1 Human: Go live on all accounts and phones

- Take a database dump.
- On each phone: its own key, add or link every Wallet account, schedule on Hourly.
- Delete or archive any manual Apple Card / Cash / Savings accounts that the FinanceKit ones replace, after checking the balances agree.
- Set a calendar reminder for the TestFlight expiry.

## Exit check

One week of background sync across all accounts and phones: no duplicates, balances and credit limit correct, no manual intervention, and the server-side `last_synced_at` uptime alert stayed quiet.
