# Phase 4: accounts and auth

[Overview](README.md) · [Working rules](working-rules.md) · [Sync contract](sync-contract.md) · Previous: [Phase 3](phase-3-server-endpoints.md) · Next: [Phase 4b](phase-4b-account-sync-repair.md)

Read the working rules before starting any task here.

**Depends on:** Server tasks need P3-S1. `P4-W1` needs `P4-S3` released. See [Parallel work](README.md#parallel-work).

**Outcome:** API key auth, web key management, and server FinanceKit account RPCs work end to end. The iOS Accounts screen is built once in [Phase 4b](phase-4b-account-sync-repair.md) (`P4b-A3`) directly on the simplified architecture instead of merging throwaway middleman and local-token code.

## Progress

Change `[ ]` to `[x]` in the task's PR (or once merged for other repos), and for human tasks when the step is done.

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [x] | P4-S1 | API keys storage and authentication | budget-server | Agent |
| [x] | P4-S2 | Sync type, provider, links and account RPCs | budget-server | Agent |
| [x] | P4-S3 | API key management RPCs (`APIKeyService`) | budget-server | Agent |
| [x] | P4-W1 | API keys settings UI (create, list, revoke) | budget | Agent |
| [x] | P4-X1 | Edge `Authorization` header check | budget-stack, infra-prod | Agent |
| [x] | — | Exit check passed | — | Human |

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

- Creating an API key in the web UI produces a working bearer token; revoking it immediately causes `FinanceKitService.GetStatus` to reject it.
- Without a key, or with a wrong or revoked one, **Test Connection** in the app says so and nothing else works.
- There is still no way to create a FinanceKit account from the web UI.
- Plaid sync still works with a FinanceKit account present.
