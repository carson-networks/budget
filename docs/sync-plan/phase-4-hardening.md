# Phase 4: hardening and follow-ups

[Overview](README.md) · [Working rules](working-rules.md) · Previous: [Phase 3](phase-3-scheduled-sync-settings-and-log.md)

**Depends on:** Phases 1–3 deployed in production.

**Outcome:** One week of unattended scheduled syncing + ad-hoc manual UI syncing runs cleanly in production, with any future enhancements captured below.

## Progress

| Done | Task | What | Repo | Who |
|---|---|---|---|---|
| [ ] | P4-H1 | One-week production soak check (scheduled + manual syncs) | — | Human |
| [ ] | — | Exit check passed | — | Human |

## Tasks

### P4-H1 One-week production soak check

Human task:
- Enable automatic syncing from the `/sync` page in production (e.g. `6h`) and observe `budget-server` logs and the **Sync log** over 7 days:
  - Confirm scheduled ticks run on cadence and complete without timeouts or lock leaks.
  - Confirm Plaid balances and transactions stay current without manual clicks.
  - Confirm manual **Sync** from the web UI works on demand (both all-accounts and single-account).
  - Confirm FinanceKit accounts continue syncing solely from the iPhone app with no interference and appear in the **Sync log** as `Push`.

## Exit check

- 7 consecutive days of unattended scheduled Plaid syncs with no unhandled errors, stuck locks, or unexpected Plaid rate-limit issues.

## Follow-ups (unscheduled)

Each item below is out of scope for Phases 1–3 and should be specified separately if needed later:

| Done | # | Item |
|---|---|---|
| [ ] | 1 | Plaid stale-sync warning in `AccountTable` (e.g. if a Plaid account has not synced in >48h, show a reconnect/sync hint distinct from FinanceKit's iPhone-app hint). |
| [ ] | 2 | Plaid item health / `ITEM_LOGIN_REQUIRED` status stored in Postgres and surfaced in the UI with a "Reconnect bank" Plaid Link update-mode button. |
| [ ] | 3 | Per-account or per-provider sync status endpoint (`GetSyncStatus`) so the UI can show live progress if a scheduled sync is already running when the page opens. |
| [ ] | 4 | Alerting (e.g. OpenObserve alert) if scheduled syncs fail consecutively or stop logging for >2× the configured sync interval. |
| [ ] | 5 | Persist the last scheduled sync timestamp in Postgres so restarts do not reset the interval clock. |
