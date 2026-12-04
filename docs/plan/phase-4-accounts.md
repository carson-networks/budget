# Phase 4: accounts and auth

[Overview](README.md) · [Working rules](working-rules.md) · [Sync contract](sync-contract.md) · Previous: [Phase 3](phase-3-server-endpoints.md) · Next: [Phase 4b](phase-4b-account-sync-repair.md)

Read the working rules before starting any task here.

**Depends on:** Server tasks need P3-S1. P4-A1 needs P3-A2 and P1-A2, and can be built against fakes before the server tasks land; the exit check needs both. See [Parallel work](README.md#parallel-work).

**Outcome:** accounts work end to end. The service requires a key, a Wallet account added in the app exists in budget-server as a FinanceKit-type account, and a second phone sees who owns it.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [x] | P4-S1 | API keys storage and authentication | budget-server | Agent |
| [x] | P4-S2 | Sync type, provider, links and account RPCs | budget-server | Agent |
| [x] | P4-S3 | API key management RPCs (`APIKeyService`) | budget-server | Agent |
| [ ] | P4-W1 | API keys settings UI (create, list, revoke) | budget | Agent |
| [ ] | P4-A1 | Accounts screen: add, take over, unlink | budget | Agent |
| [x] | P4-X1 | Edge `Authorization` header check | budget-stack, infra-prod | Agent |
| [ ] | — | Exit check passed | — | Human |

Other than API key management (`P4-W1`), the web UI's account views stay untouched until phase 8, so a FinanceKit account shows there as "Manual" for now.

## Tasks

### P4-S1 API keys storage and authentication

- Migration: the `api_keys` table from the contract.
- Storage reader/writer for keys, following `internal/storage/plaid/`; interfaces added to `.mockery.yaml`.
- Key generation/hashing helper (32 random bytes, unpadded base64url, SHA-256 stored).
- A Connect interceptor applied to `FinanceKitService` only: missing, unknown or revoked key → `Unauthenticated`; a valid key touches `last_used_at` (at most once a minute) and puts the key's id and name on the context. Constant-time comparison is not needed since lookup is by hash, but never log the key or the hash.
- Implement `GetStatus`: the key's name and the server version.
- The existing services are not wrapped and behave as before.

Acceptance: tests for key generation/hashing and each auth outcome; a test proving `AccountService` and the other existing services still answer without a header; a log search after the tests finds no key material.

### P4-S2 Sync type, provider, links and account RPCs

- `SyncType_FinanceKit SyncType = 2` in `internal/storage/sync/model.go`.
- No-op provider `internal/sync/providers/financekit.go` (`Sync` returns an empty `SyncResult`), registered in `main.go`. Phase 10 makes it send a silent push.
- Migration: `financekit_account_links` from the contract. Storage reader/writer in `internal/storage/financekit/`.
- Action `financekit_link_account.go`: in one transaction, either creates the account, its `syncs` row and the link, or attaches a link to an existing FinanceKit-type account and changes its owner.
- Implement `ListAccounts`, `LinkAccount` and `UnlinkAccount`, replacing their `Unimplemented` responses, with the contract's error codes.
  - `LinkAccount` is idempotent: the same key linking the same FinanceKit ID again returns the same `account_id`.
  - Linking an account owned by another active key without `take_over` → `FailedPrecondition`, with the owner's key name in the message.
  - `UnlinkAccount` removes the caller's link row only.
- Populate `Account.integration` from the `syncs` row in `AccountService.ListAccounts`.
- `AccountService.CreateAccount` keeps creating manual accounts only; nothing outside `LinkAccount` can produce a FinanceKit-type account.
- No proto changes.

Acceptance:
- Tests: action; provider; a sync-all with one Plaid and one FinanceKit account succeeds; `FinanceKitService.ListAccounts` excludes manual and Plaid accounts; `AccountService.ListAccounts` reports all three integrations; idempotent relink; take-over with the same and with a different FinanceKit ID; non-USD refused.
- Deleting a FinanceKit account through the existing `DeleteAccount` works and removes its links.

### P4-A1 Accounts screen: add, take over, unlink

- Accounts tab, the app's main screen. Rows are the union of Wallet accounts (from `FinanceDataSource`) and `ListAccounts`, joined on FinanceKit account ID, each in one of these states: **Not Added**, **Syncing** (linked and owned by this phone), **Synced by <key name>** (owned by another key), **Removed from Wallet** (linked here but no longer shared by FinanceKit), **Deleted on Server** (was linked, now gone).
- **Add to Budget** on a "Not Added" row: a sheet with a name field that starts empty and shows `displayName` as its placeholder (a blank name sends `displayName`); type and subtype come from the Wallet account (see the contract's mapping); then `LinkAccount` with `new_account`.
- When the server already has an unowned-by-me FinanceKit account that plausibly is the same one (same institution and type), the sheet offers **Link to Existing** as well, which calls `LinkAccount` with `existing_account_id` and `take_over`.
- **Take Over** on a "Synced by" row, behind a confirmation that explains the other phone will stop syncing it.
- **Stop Syncing** (swipe action): `UnlinkAccount`, clears that account's tokens. Says plainly that the account and its transactions stay in budget and can be deleted from the web app.
- The join and state derivation are one pure function in `Domain` with unit tests. `AccountsModel` in `Features` reads Wallet accounts through `FinanceDataSource` and everything from the server through `AccountLinking` in `Domain`, which also runs every action; it is tested against fakes from `Fakes` and never sees `BudgetAPI` or tokens. `AccountLinker` in `Sync` implements `AccountLinking`: it calls `BudgetAPI`, and for **Stop Syncing** clears the account's tokens through `TokenStoring`. `AccountLinker` is tested in `SyncTests` against `FakeBudgetAPI` and `InMemoryTokenStore`.
- `BudgetAPI` (`Domain`), `ConnectBudgetAPI` (`BudgetClient`) and `FakeBudgetAPI` (`Fakes`) gain `listAccounts`, `linkAccount` and `unlinkAccount`, exchanging `Domain` values named for what they mean (`BudgetAccount`, `AccountLink`, ...), and `BudgetAPIError` gains `.failedPrecondition`. `BudgetClientTests` covers the new request bodies.
- Settings shows the key name from `ServerStatus`, through `ServerConnecting`.

Acceptance: unit tests for every row state and each action's success and failure; in the Simulator against `make start-local`, adding the fixture's two accounts creates them in budget-server and they appear in the web app.

### P4-S3 API key management RPCs (`APIKeyService`)

- Add `proto/apikey/v1/apikey.proto` with `APIKeyService`: `ListAPIKeys`, `CreateAPIKey` (returns the raw bearer token once), and `RevokeAPIKey`. Run `make proto-generate`.
- Implement Connect handlers in `internal/connecthandlers/v1/apikey/` using `internal/storage/apikey` and `internal/auth.GenerateKey`, registered on the existing (unwrapped) Connect server in `api/connect.go`.
- Never log raw keys or hashes.

Acceptance: tests for `CreateAPIKey`, `ListAPIKeys`, and `RevokeAPIKey` (including validation and already-revoked / not-found errors); a key returned by `CreateAPIKey` works as a bearer token on `FinanceKitService.GetStatus` in budget-stack and stops working after `RevokeAPIKey`; no key material in logs.

### P4-W1 API keys settings UI

**Depends on:** `P4-S3` released (so the TypeScript Connect client can be regenerated from the new `budget-server` proto tag).

- Regenerate TypeScript Connect clients from the `budget-server` release tag that includes `APIKeyService`.
- Add query/mutation hooks in `src/queries/` for listing, creating, and revoking API keys.
- Add an API keys section/page in the web UI:
  - Lists keys with name, created date, last used, and revoked status.
  - Create key form (name, e.g. `"Carson's iPhone"`): shows the generated key **once** in a modal/callout with a copy button and a warning that it will not be shown again.
  - Revoke action with confirmation.

Acceptance: `pnpm lint`, `pnpm test`, `pnpm build` pass; creating a key in the web UI against `make start-local` in budget-stack produces a working bearer token for `FinanceKitService.GetStatus`, and revoking it in the UI immediately rejects subsequent calls.

### P4-X1 Edge `Authorization` header check

- Confirm the edge Caddyfile in `budget-stack` and `infra-prod/app-prod/budget/` passes the `Authorization` header through unchanged; no change is expected.

Acceptance: an authenticated `FinanceKitService.GetStatus` request succeeds through the edge proxy in budget-stack.

## Exit check

- Without a key, or with a wrong or revoked one, **Test Connection** says so and nothing else works.
- Adding a Wallet account in the app creates it in budget-server; it shows in the web UI's account list.
- The second phone, with its own key, shows that account as "Synced by <first phone>" and can take it over.
- A manual account and a Plaid account do **not** appear in the app.
- There is still no way to create a FinanceKit account from the web UI.
- Plaid sync still works with a FinanceKit account present.
