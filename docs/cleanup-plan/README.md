# Cleanup plan

Status: not started

## Goal

Fix the known bugs in the web and iOS apps, then remove code, tests and docs that do no useful work. Every open issue is in one of two lists:

- [Bugs](bugs.md): 53 bugs, numbered B1 to B53.
- [Cleanup](cleanup.md): 210 items, numbered C1 to C210, removing about 4,900 lines.

The [shared working rules](../plan/working-rules.md) apply to every task here.

## Priorities

| Priority | Bugs                                           | Count | Cleanup                                   | Items | Lines |
| -------- | ---------------------------------------------- | ----- | ----------------------------------------- | ----- | ----- |
| 1        | Can save wrong data, hide data or block access | 4     | Low risk, can be done now                 | 144   | 2,571 |
| 2        | Affects normal use                             | 21    | Low risk, needs shared code written first | 38    | 940   |
| 3        | Rare, cosmetic or development only             | 28    | Riskier, or waits on a bug or decision    | 28    | 1,416 |

Each line is counted once. Totals for duplicate logic and copied test setup are partly estimates, because the shared replacement is not written yet.

## Bugs by area

| Area            | Priority 1 | Priority 2         | Priority 3                   |
| --------------- | ---------- | ------------------ | ---------------------------- |
| Budget          | B1, B2     | B7, B8, B9, B10    | B26, B27, B28                |
| Categories      | B3         | B13, B14           | -                            |
| Navigation      | B4         | -                  | -                            |
| Data loading    | -          | B5, B6             | -                            |
| Transactions    | -          | B11, B12           | B29, B30                     |
| Accounts        | -          | B15, B16, B17, B18 | B32, B33, B34, B35           |
| Settings        | -          | B19                | B36, B37, B38                |
| Appearance      | -          | B20                | -                            |
| iOS sync        | -          | B21                | B45                          |
| iOS accounts    | -          | B22, B23           | B40, B41, B42                |
| iOS settings    | -          | B24                | B46, B47, B48, B49, B50, B51 |
| CI              | -          | B25                | B53                          |
| Accessibility   | -          | -                  | B31                          |
| Errors          | -          | -                  | B39                          |
| iOS onboarding  | -          | -                  | B43, B44                     |
| iOS sample data | -          | -                  | B52                          |

## Cleanup by category

| Category                        | Items | Lines | Priority 1 | Priority 2 | Priority 3 |
| ------------------------------- | ----- | ----- | ---------- | ---------- | ---------- |
| Tests that cannot fail          | 12    | 74    | 72         | 0          | 2          |
| Repeated tests                  | 37    | 1,163 | 1,129      | 0          | 34         |
| Copied test setup               | 14    | 514   | 0          | 498        | 16         |
| Duplicate logic                 | 32    | 707   | 0          | 442        | 265        |
| Dead code                       | 26    | 1,491 | 707        | 0          | 784        |
| Unused wrappers and options     | 26    | 422   | 315        | 0          | 107        |
| Legacy and impossible cases     | 20    | 147   | 76         | 0          | 71         |
| Redundant state and memoisation | 6     | 105   | 35         | 0          | 70         |
| Comments and types              | 10    | 88    | 88         | 0          | 0          |
| Docs and config                 | 27    | 216   | 149        | 0          | 67         |

916 of the dead code lines are generated files (C97 and C96).

## Suggested order

| Done | #   | Step                                   | Why here                                                     |
| ---- | --- | -------------------------------------- | ------------------------------------------------------------ |
| [ ]  | 1   | B1 and B2                              | They save wrong budget amounts, and both fixes are small     |
| [ ]  | 2   | B3, B13 and B14                        | The category form can hide categories or save the wrong type |
| [ ]  | 3   | B5 and B6                              | Each is one shared fix that covers many screens              |
| [ ]  | 4   | Other priority 1 and 2 bugs, by area   | One area per branch keeps reviews small                      |
| [ ]  | 5   | Priority 1 cleanup, by category        | Low risk and most of the lines                               |
| [ ]  | 6   | Priority 3 bugs and priority 2 cleanup | Smaller gains                                                |
| [ ]  | 7   | Priority 3 cleanup                     | Needs the bugs and decisions it depends on                   |

Fix a bug before cleaning up the same file. Keep bug fixes and cleanup in separate changes. After each cleanup change, run the full web or iOS test suite.

## Decisions needed

| #   | Question                                                                              | Affects               | Recommendation                                                                                       |
| --- | ------------------------------------------------------------------------------------- | --------------------- | ---------------------------------------------------------------------------------------------------- |
| 1   | Which calendar day should an Apple Wallet purchase use?                               | B12                   | The phone's local day, sent as UTC midnight like Plaid dates. Stored rows need a resync or migration |
| 2   | Should Plaid accounts keep an editable starting balance?                              | B35                   | No; make it read-only as for Apple Wallet                                                            |
| 3   | May `.agents/best-practices.md` be updated? It only changes with the owner's approval | C204, C149, C60, C102 | Yes, together with each change                                                                       |
| 4   | Does development need Vite file polling?                                              | C117                  | Remove it unless someone works in a container or on a network drive                                  |
| 5   | Is there an Uptime Kuma alert on `last_synced_at`?                                    | C190                  | If not, remove the claims from the phase 9 doc                                                       |
| 6   | Will the unused Wallet fields be needed?                                              | C98                   | Remove them; they are easy to add back                                                               |
| 7   | Should iOS keep the generated account client it does not use?                         | C96                   | Leave it; generated code costs little                                                                |
| 8   | Should changing server clear pause state and the call log?                            | B51                   | Clear the pause state, and correct the doc about the prompt                                          |
| 9   | Should budget-server let a category lose its parent, and reject deeper nesting?       | B3, B13               | Yes to both                                                                                          |

## Checked and kept

These look removable but are needed:

- `AccountRowView.swift:32-40`: the hand-written VoiceOver label is deliberate.
- `ConnectBudgetAPITests.swift:472-526`: phase 9 requires the near-midnight test. Rewrite it with B12.
- `SyncEngine.swift:114-117,145-148`: a Keychain failure ends as "not configured" here, but the user does not see it.
- `AppleWalletCallout/Modal.test.tsx:24-30`: the only check that the modal starts closed.
- `App.test.tsx:59-71`: the only app-level check of the Month and Matrix switch.
- The 360/5 defaults in `src/models/settings.ts`: needed to fix B19.
- `TransactionsTable.test.tsx:58-69`: becomes the only sign-formatting check after C38.
