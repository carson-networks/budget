# Working rules

Rules for the implementing agent. They apply to every task in every phase. Back to the [overview](README.md).

Each phase ends with something a person can see working. Phases are not strictly sequential: each phase file has a **Depends on** line, and the overview's [Parallel work](README.md#parallel-work) section shows which tracks can run together. Do not start a task until the tasks it depends on are merged, and where it needs a server release, released.

## Systems

| Key | Repo | Local path | What changes there |
|---|---|---|---|
| **S** | `carson-networks/budget-server` | `../budget-server` | Sync orchestrator, Plaid provider, `SyncAccounts` handler, settings storage and `SettingsService`, scheduler, graceful shutdown |
| **W** | `carson-networks/budget` | `src/` in this repo | Web UI queries, helpers, sync buttons, `Last synced` display, Settings page |
| **X** | `carson-networks/budget-stack`, `carson-networks/infra-prod` | `../budget-stack`, `../infra-prod` | Pinned release versions, local builds, production deploys |

Task IDs are `P<phase>-<system><n>`; human tasks use `H`. Within one system (`S`, `W`, or `X`), do a phase's tasks in the order its progress table lists them. Tasks for different systems may run in parallel unless the task says it needs another.

## Who does what

- **Agent** tasks are everything not marked otherwise.
- **Human** tasks need production access, real Plaid credentials, or release tagging/deploys. Do not attempt them. Prepare whatever they need (files, exact commands, a checklist), then stop and report.
- A phase's exit check is always run by the human, after releasing and deploying that phase. Finish all agent tasks, summarise what to test, and stop.

## Rules for every task

- One branch and one PR per task per repo, branched from that repo's default branch. Never push to a default branch, never merge, never tag a release.
- Never commit secrets, Plaid credentials, or `.env` values.
- Financial data stays out of logs at info level: counts, IDs, durations, and error codes only — no merchant names, transaction names, or amounts.
- Comments: one-line "why" only, no long explanatory blocks.
- **Add API with its caller.** Do not add unused types, config flags, or helper functions without a caller in the same PR or the immediately following task named in the PR.
- Do not weaken or delete an existing test to make a change pass.
- **Keep the progress tables current as you go.** Each phase file opens with one. Tick an agent task's row in its own PR (when the task lives in this repo) or once its PR is merged (when it lives in another repo), and tick a human task's row once the human says it's done. When the human reports a phase's exit check passed, tick its row in the overview's phase table too.
- A task is done when its acceptance items hold and the repo's checks pass. Paste the check output in the PR description. If a check cannot be run, say so; do not claim it passed.
- Stop and ask instead of guessing when: a task would require a `.proto` change, an existing FinanceKit behavior would change, or a migration would touch existing rows.

## Repo checks

| Area | Run before opening a PR | Conventions |
|---|---|---|
| `budget-server` | `make format`, `go test ./...`, then `make start-local` in `budget-stack` and exercise the change there | `budget-server/plan/dev-rules.md`. Build with docker, not `go run`. No message argument on `assert`/`require`. Only use `t.Run` inside table-driven test loops; otherwise write top-level `Test*` functions. |
| Web (`src/`) | `pnpm lint`, `pnpm test`, `pnpm build`, then `make start-local` in `budget-stack` and check the change in the browser | `spec/arch.md`. Server state only through `src/queries/`; only `src/connectRPC/` imports generated code; logic in pure functions with unit tests. |

## Running and testing locally

- **`budget-stack` is the local environment.** Anything beyond unit tests is done with the whole stack up: Postgres, `budget-server`, the web app, and the Caddy edge proxy.
- **Use local builds of what you changed.** `make start-local` in `budget-stack` builds `web` and `budget-server` from the sibling checkouts (rerun it after a change); `make start` switches back to pinned releases.
- **Unit tests stay in their area** and must not require Postgres, Plaid network access, or the running stack.
- **Never test against a real database.** Code that reads or writes storage depends on an interface (for example `Read() *storage.Reader`, as `internal/sync`, `internal/operator`, and `connecthandlers.Deps.Storage` do), and tests supply mockery mocks (`storage.Reader{Settings: mock}`, `NewWriterForTest()`). Add the interface and a `.mockery.yaml` entry instead of a test-only override field.
- **When testing across repos,** check out each repo's branch side by side and run them together in `budget-stack` before opening PRs. Note in each PR which sibling branch it was tested against.
- **Record what you ran.** Each PR description lists the commands used and what was observed.

## Releases and deploys

Every phase ends with the human merging its PRs, tagging releases (`vX.Y.Z` in `budget-server` and `budget`), and bumping pinned versions in `budget-stack` and `infra-prod`. This is implied and not listed as a task. Deploy `budget-server` before the web build when a phase depends on server behavior.

## Patterns to follow

| Need | Copy the shape of |
|---|---|
| Sync orchestrator & tests | `budget-server/internal/sync/orchestrator.go` and `orchestrator_test.go` |
| Plaid provider & tests | `budget-server/internal/sync/providers/plaid.go` and `plaid_test.go` |
| Account Connect handler & tests | `budget-server/internal/connecthandlers/v1/account/list_accounts.go` and `list_accounts_test.go` |
| Web mutation & tests | `budget/src/queries/accounts.ts` and `accounts.test.tsx` |
| Pure UI helpers & tests | `budget/src/components/Account/AccountsView/accountSyncLabel.ts` and `accountSyncLabel.test.ts` |
| Accounts UI & tests | `budget/src/components/Account/AccountsView/AccountsView.tsx` and `AccountsView.test.tsx` |
| Migration, Bob storage reader/writer | `budget-server/scripts/db_migrations/migrations/000009_create_api_keys_table.up.sql` and `budget-server/internal/storage/apikey/` |
| Operator action | `budget-server/internal/operator/actions/create_api_key.go` |
| Settings-style Connect handler & tests | `budget-server/internal/connecthandlers/v1/apikey/` |
| Settings-style web page & tests | `budget/src/components/ApiKeys/ApiKeysView.tsx` and `ApiKeysView.test.tsx` |
