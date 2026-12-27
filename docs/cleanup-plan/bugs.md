# Bugs

[Overview](README.md) · [Bugs](bugs.md) · [Cleanup](cleanup.md)

Priority 1 can save wrong data, hide data or block access. Priority 2 affects normal use. Priority 3 is rare, cosmetic or limited to development. **Checked** says how the bug was confirmed: _Reproduced_ in a test, _Partly reproduced_, or _Read only_ (traced in the code but not run).

Tick a bug when its fix and a regression test are merged.

## Priority 1

| Done | ID  | Area       | Bug                                                     |
| ---- | --- | ---------- | ------------------------------------------------------- |
| [ ]  | B1  | Budget     | An edited budget can overwrite the next month's         |
| [ ]  | B2  | Budget     | Pasting "1,234" into an empty budget cell saves $1      |
| [ ]  | B3  | Categories | Nesting a parent that has children hides those children |
| [ ]  | B4  | Navigation | The sidebar cannot be used by keyboard                  |

### B1 An edited budget can overwrite the next month's

- **Problem:** Change March from $400 to $450 and click **Next month** before the save finishes. April's cell shows $450; clicking in and out of it saves $450 to April. Happens in both directions when the two months started with the same amount.
- **Where:** `src/components/BudgetView/BudgetMonthView/SegmentBudgetTable.tsx:144-149,191-195`, `MonthView.tsx:71-81`, `shared/BudgetCellInput.tsx:35-37`
- **Fix:** Include the month in the `SegmentBudgetTable` key. Add a regression test for edit, change month, focus, blur.
- **Checked:** Reproduced

### B2 Pasting "1,234" into an empty budget cell saves $1

- **Problem:** Mantine's paste handling reads the comma as a decimal point. "$1,234" and "1,234.56" fail the same way.
- **Where:** `src/components/BudgetView/shared/BudgetCellInput.tsx:68-81`
- **Fix:** Set `allowedDecimalSeparators={["."]}`.
- **Checked:** Reproduced (simulated browser)

### B3 Nesting a parent that has children hides those children

- **Problem:** Give a category with children a parent of its own. Its children disappear from the Categories page and the budget tables while totals still count them. B13 means the app cannot undo it.
- **Where:** `src/components/Category/EditCategoryModal/Modal.tsx:107-111`, `categoryForm.ts:75-84`, `CategoriesView/categorySegments.ts:26-32`
- **Fix:** Disable the parent field for categories with children, and reject it in budget-server.
- **Checked:** Reproduced

### B4 The sidebar cannot be used by keyboard

- **Problem:** The five route items render as links without an `href`, so Tab skips them.
- **Where:** `src/components/AppShell/SidebarNavItem.tsx:50-57`, `AppSidebar.tsx:40-49`
- **Fix:** Render them with `component={Link}` and `to`, and query them by link role in tests.
- **Checked:** Reproduced

## Priority 2

| Done | ID  | Area         | Bug                                                                  |
| ---- | --- | ------------ | -------------------------------------------------------------------- |
| [ ]  | B5  | Data loading | Only the first 50 categories and accounts load                       |
| [ ]  | B6  | Data loading | A failed background refresh replaces a loaded page with an error     |
| [ ]  | B7  | Budget       | A failed budget save shows no error                                  |
| [ ]  | B8  | Budget       | The previous month's budgets show under the new month's label        |
| [ ]  | B9  | Budget       | An empty budget cell can show a digit that was never saved           |
| [ ]  | B10 | Budget       | Month-view budget inputs have no accessible name                     |
| [ ]  | B11 | Transactions | Failed "reviewed" marks give no error                                |
| [ ]  | B12 | Transactions | Evening Apple Wallet purchases land on the next day or month         |
| [ ]  | B13 | Categories   | Clearing a category's parent does nothing                            |
| [ ]  | B14 | Categories   | A new subcategory under an Income parent is saved as Expense         |
| [ ]  | B15 | Accounts     | "Connect bank" works only once per visit                             |
| [ ]  | B16 | Accounts     | "Connect bank" does nothing after a failed link                      |
| [ ]  | B17 | Accounts     | Delete and revoke errors are hidden behind the confirmation dialog   |
| [ ]  | B18 | Accounts     | An account's transactions cannot be opened by keyboard               |
| [ ]  | B19 | Settings     | Unset sync settings show 0/0 instead of 360/5                        |
| [ ]  | B20 | Appearance   | Choosing the System theme can stick on light                         |
| [ ]  | B21 | iOS sync     | An account shows "Up to Date" after the server rejected its data     |
| [ ]  | B22 | iOS accounts | The accounts list stays out of date after detail or settings changes |
| [ ]  | B23 | iOS accounts | A failed link in Add Account shows no error                          |
| [ ]  | B24 | iOS settings | A Keychain read failure looks like a first run                       |
| [ ]  | B25 | CI           | Self-hosted Renovate cannot regenerate the proto client              |

### B5 Only the first 50 categories and accounts load

- **Problem:** budget-server pages at 50 and only the account transactions page fetches more. Later categories are missing from tables, pickers and budget totals, a child whose parent is on page 2 shows as top level, and later accounts are missing or show raw IDs. Disabled categories count toward the 50.
- **Where:** `src/queries/categories.ts:34-51`, `src/queries/accounts.ts:34-51`, `src/hooks/useBudgetInputs.ts:9`, `src/hooks/useReferenceData.ts:16-20`, and every screen using them
- **Fix:** Fetch all pages inside the two list queries. That also unblocks C68.
- **Checked:** Reproduced

### B6 A failed background refresh replaces a loaded page with an error

- **Problem:** After retries fail, views check `error` before `data`. Open forms close and lose edits, and a newly created API or Apple Wallet token is hidden or lost.
- **Where:** `CategoriesView.tsx:41-43`, `AccountsView.tsx:69-71`, `AccountTransactionsView.tsx:70-71`, `MonthView.tsx:45-47`, `ApiKeysView.tsx:63-65`, `SettingsView.tsx:17-19`, `TransactionsView.tsx:42-44,60-63`, `src/hooks/useTransactions.ts:29`, `src/hooks/useReferenceData.ts:31`; same pattern in `MatrixView.tsx:26` and `BudgetCategoryTransactionsView.tsx:27`
- **Fix:** Show the full-page error only when there is no data; otherwise show it inline.
- **Checked:** Reproduced in most views

### B7 A failed budget save shows no error

- **Problem:** The cell reverts to the old amount with no message, in both the month and matrix views.
- **Where:** `src/components/BudgetView/BudgetMonthView/SegmentBudgetTable.tsx:45-63`, `shared/BudgetCellInput.tsx:62-64`, `BudgetMatrixView/MatrixTable.tsx`
- **Fix:** Show the mutation's error in an alert in both tables.
- **Checked:** Reproduced (month view)

### B8 The previous month's budgets show under the new month's label

- **Problem:** While a new month loads, old budgets appear with $0 actuals, no busy state and editable inputs. Typing the same amount is dropped, and a half-typed amount is lost when the data arrives.
- **Where:** `src/components/BudgetView/BudgetMonthView/useBudgetMonthData.ts:23-30`, `MonthView.tsx:71-83`
- **Fix:** Expose `isRefreshing` and disable inputs while it is true, as the matrix does.
- **Checked:** Reproduced

### B9 An empty budget cell can show a digit that was never saved

- **Problem:** In an empty cell, a failed save of 250, or typing 25 then select-all and Delete, leaves "$2" on screen.
- **Where:** `src/components/BudgetView/shared/BudgetCellInput.tsx:80`
- **Fix:** Pass `value={val}` instead of `undefined` for empty.
- **Checked:** Reproduced

### B10 Month-view budget inputs have no accessible name

- **Problem:** Screen readers announce an unlabelled field on every row. The matrix passes a label.
- **Where:** `src/components/BudgetView/BudgetMonthView/SegmentBudgetTable.tsx:144-149,191-195`
- **Fix:** Pass a category and month label, and make `label` required.
- **Checked:** Reproduced

### B11 Failed "reviewed" marks give no error

- **Problem:** Mark A, then B before A finishes. If A fails, its row returns with no message, and the rollback can briefly bring B back too.
- **Where:** `src/components/TransactionsView/useTransactionReviewing.tsx:8-23`, `src/queries/optimistic.ts:19-30`
- **Fix:** Track each mutation's failure, or disable the control while one is pending.
- **Checked:** Reproduced

### B12 Evening Apple Wallet purchases land on the next day or month

- **Problem:** iOS sends an exact time, while the web list and the server's month totals use UTC days. In UTC-6, a purchase after 6 pm on the last day counts in next month's budget. Plaid dates are stored as UTC midnight, so changing only the web would break them.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/BudgetClient/WalletTransaction+Wire.swift:18`, `src/components/TransactionsView/groupTransactionsByDate.ts:11-15`, budget-server month filter and totals
- **Fix:** Needs decision 1. Then change the sender or server, and migrate or resync stored rows. Rewrite the midnight test in `ConnectBudgetAPITests.swift:472-526` with it.
- **Checked:** Reproduced (web half)

### B13 Clearing a category's parent does nothing

- **Problem:** The form closes as if saved. budget-server treats a missing or empty parent as unchanged.
- **Where:** `src/components/Category/categoryForm.ts:62-73`, `EditCategoryModal/Modal.tsx:107-111`, `CreateCategoryModal/ParentCategoryField.tsx:18`
- **Fix:** Remove the clear option when editing a leaf. Un-nesting a parent needs a budget-server change.
- **Checked:** Reproduced

### B14 A new subcategory under an Income parent is saved as Expense

- **Problem:** The type defaults to Expense, nothing compares it with the parent, and it cannot be changed later.
- **Where:** `src/components/Category/CreateCategoryModal/Modal.tsx:93-104`, `categoryForm.ts:18-25,49-60`
- **Fix:** Take the type from the selected parent.
- **Checked:** Reproduced

### B15 "Connect bank" works only once per visit

- **Problem:** After closing Plaid or linking one bank, the button does nothing until the page is reopened. The hook calls `open()` on the destroyed instance.
- **Where:** `src/plaid/useConnectedAccountFlow.ts:43-62`
- **Fix:** Mount the `usePlaidLink` part in a child keyed per attempt. Add an exit-then-reopen test.
- **Checked:** Reproduced

### B16 "Connect bank" does nothing after a failed link

- **Problem:** A failed token exchange never clears the cached link token.
- **Where:** `src/plaid/useConnectedAccountFlow.ts:26-41,64-72`
- **Fix:** Clear the token when the exchange settles. Fix together with B15.
- **Checked:** Reproduced

### B17 Delete and revoke errors are hidden behind the confirmation dialog

- **Problem:** A failed account delete or API key revoke shows its error in the view underneath.
- **Where:** `src/components/Account/EditAccountModal/Modal.tsx:71-72,94-98`, `src/components/ApiKeys/ApiKeysView.tsx:52-57,161-167`
- **Fix:** Give `DeleteConfirmModal` an error to show, or close it on failure.
- **Checked:** Reproduced

### B18 An account's transactions cannot be opened by keyboard

- **Problem:** The table row only has a click handler.
- **Where:** `src/components/Account/AccountsView/AccountTable.tsx:90-94,124-126`
- **Fix:** Make the account name a link to `/accounts/:id`.
- **Checked:** Reproduced

### B19 Unset sync settings show 0/0 instead of 360/5

- **Problem:** budget-server sends zeros when nothing is saved, so the web defaults never apply. Turning sync on fails validation until both values are typed.
- **Where:** `src/models/settings.ts:21-39`
- **Fix:** Treat zero minutes as unset. Correct `docs/sync-plan/phase-3-settings-foundation.md:29,114,155`, which says the server returns defaults.
- **Checked:** Reproduced (web half)

### B20 Choosing the System theme can stick on light

- **Problem:** With a saved Light or Dark preference and a dark system, System stays light until reload.
- **Where:** `src/stores/shell/useShellStore.ts:36-41`, `src/App.tsx:21-31`
- **Fix:** Always pass `defaultColorScheme="auto"` and leave `forceColorScheme` undefined for System. Do C128 at the same time.
- **Checked:** Reproduced

### B21 An account shows "Up to Date" after the server rejected its data

- **Problem:** Sync Now also clears an existing "Paused (Invalid Data)" label. Not-found and failed-precondition replies behave the same.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/Sync/SyncEngine.swift:325-333`, `Features/Accounts/SyncStatusModel.swift:87-89`, `AccountDetailModel.swift:157-158`
- **Fix:** Return per-account failures in `SyncRunResult` and show them on the row and detail screen.
- **Checked:** Reproduced

### B22 The accounts list stays out of date after detail or settings changes

- **Problem:** After Stop Syncing, Sync Now or Full Resync on the detail screen, the list keeps its old rows. Changing the server or key also leaves the old server's accounts on screen, and linking from them sends old IDs to the new server.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/Features/Accounts/AccountsModel.swift:60-66`, `AccountDetailModel.swift:101-149`, `Features/Settings/SettingsModel.swift:192-208`
- **Fix:** Reload `AccountsModel` after detail actions and after saved settings change.
- **Checked:** Reproduced (settings case read only)

### B23 A failed link in Add Account shows no error

- **Problem:** The spinner stops and the sheet stays open. The only alert is on the view underneath.
- **Where:** `ios/OpenPersonalFinance/Features/Accounts/AddAccountSheet.swift:30-60`, `AccountsView.swift:101-103,145-155`
- **Fix:** Show `actionError` in the sheet.
- **Checked:** Partly reproduced

### B24 A Keychain read failure looks like a first run

- **Problem:** The app shows an empty Connect to Server form with no error or retry. Saved credentials are not erased. Expected to be rare.
- **Where:** `ios/OpenPersonalFinance/ContentView.swift:15-18,44`, `ios/OpenPersonalFinanceKit/Sources/Features/Settings/SettingsModel.swift:142-146`
- **Fix:** Show a retry state when `loadFailed` is set, and test it.
- **Checked:** Reproduced (model)

### B25 Self-hosted Renovate cannot regenerate the proto client

- **Problem:** Its allowed commands omit `pnpm install --frozen-lockfile` and `pnpm run generate`, so budget-server proto updates arrive without regenerated code.
- **Where:** `../infra-prod/gha-runner-2/renovate/config.js:9`, `renovate.json:47-50`
- **Fix:** Allow both commands in infra-prod, then do C185.
- **Checked:** Read only

## Priority 3

| Done | ID  | Area            | Bug                                                             |
| ---- | --- | --------------- | --------------------------------------------------------------- |
| [ ]  | B26 | Budget          | Month totals can show -$0.00                                    |
| [ ]  | B27 | Budget          | The matrix shows -$0 for small negative amounts                 |
| [ ]  | B28 | Budget          | The first cell of shaded matrix rows is not shaded              |
| [ ]  | B29 | Transactions    | "Try again" after a failed load-more shows no progress          |
| [ ]  | B30 | Transactions    | List selectors create new rows on every render                  |
| [ ]  | B31 | Accessibility   | Close buttons have no accessible name                           |
| [ ]  | B32 | Accounts        | An old save error hides a later delete error                    |
| [ ]  | B33 | Accounts        | Linking a bank adds a duplicate history entry                   |
| [ ]  | B34 | Accounts        | A blocked Plaid script gives no error                           |
| [ ]  | B35 | Accounts        | Plaid accounts keep an editable starting balance                |
| [ ]  | B36 | Settings        | Settings shows defaults as if saved while offline               |
| [ ]  | B37 | Settings        | An invalid minute value blocks turning sync off                 |
| [ ]  | B38 | Settings        | The sync interval has no upper limit                            |
| [ ]  | B39 | Errors          | Error messages show the raw RPC code                            |
| [ ]  | B40 | iOS accounts    | A second confirmed action is dropped                            |
| [ ]  | B41 | iOS accounts    | A reload after unlinking is skipped if one is already running   |
| [ ]  | B42 | iOS accounts    | Account detail shows Wallet read failures as "Transactions (0)" |
| [ ]  | B43 | iOS onboarding  | Onboarding may not notice access granted in iOS Settings        |
| [ ]  | B44 | iOS onboarding  | The privacy text is out of date                                 |
| [ ]  | B45 | iOS sync        | A failed access check is reported as "Wallet Access Off"        |
| [ ]  | B46 | iOS settings    | Debug builds accept some public hosts as local                  |
| [ ]  | B47 | iOS settings    | Debug builds reject the IPv6 loopback address                   |
| [ ]  | B48 | iOS settings    | "API Key Rejected" stays after saving a working key             |
| [ ]  | B49 | iOS settings    | A failed sync-frequency save leaves the new schedule running    |
| [ ]  | B50 | iOS settings    | A connection test result can appear next to untested text       |
| [ ]  | B51 | iOS settings    | Changing server keeps the old pause state and call log          |
| [ ]  | B52 | iOS sample data | Full Resync drops a sample transaction                          |
| [ ]  | B53 | CI              | The web proto check misses new generated files                  |

### B26 Month totals can show -$0.00

- **Problem:** Float sums of a fully spent budget come out slightly negative.
- **Where:** `src/components/BudgetView/BudgetMonthView/MonthTotalsTable.tsx:10-12`
- **Fix:** Round to cents and normalise negative zero.
- **Checked:** Reproduced

### B27 The matrix shows -$0 for small negative amounts

- **Problem:** Amounts between -0.50 and 0 round to negative zero.
- **Where:** `src/components/BudgetView/BudgetMatrixView/budgetMatrix.ts:45-51`
- **Fix:** Add `signDisplay: "negative"`.
- **Checked:** Reproduced

### B28 The first cell of shaded matrix rows is not shaded

- **Problem:** A more specific first-column rule overrides the shading on header, root and total rows.
- **Where:** `src/components/BudgetView/BudgetMatrixView/matrix.css:7-26`
- **Fix:** Raise the shaded selectors' specificity.
- **Checked:** Reproduced

### B29 "Try again" after a failed load-more shows no progress

- **Problem:** The red error stays until the retry ends, and a second click sends another request.
- **Where:** `src/components/TransactionsView/TransactionsList.tsx:115-133`
- **Fix:** Check `isFetchingNextPage` before the error.
- **Checked:** Reproduced

### B30 List selectors create new rows on every render

- **Problem:** This defeats the table's memoisation. The cost has not been measured.
- **Where:** `src/queries/transactions.ts:84-91`, `src/queries/accounts.ts:46-50`
- **Fix:** Move the `select` functions to module level.
- **Checked:** Reproduced

### B31 Close buttons have no accessible name

- **Problem:** Six dismissible alerts and the modal close buttons are unnamed.
- **Where:** `AccountsView.tsx:101-128` (3), `AccountTransactionsView.tsx:56-62`, `ApiKeysView.tsx:108-113`, `ProviderSyncCard.tsx:131-136`, and the shared modals
- **Fix:** Pass `closeButtonLabel`. C82 covers four of the alerts.
- **Checked:** Reproduced (one alert; rest read)

### B32 An old save error hides a later delete error

- **Problem:** After a failed save, a failed delete still shows the save error.
- **Where:** `src/components/Account/EditAccountModal/Modal.tsx:94-98`
- **Fix:** Reset the other mutation before starting one.
- **Checked:** Reproduced

### B33 Linking a bank adds a duplicate history entry

- **Problem:** The first Back press stays on `/accounts`.
- **Where:** `src/components/Account/AccountsView/AccountsView.tsx:61`
- **Fix:** Fixed by C144.
- **Checked:** Reproduced

### B34 A blocked Plaid script gives no error

- **Problem:** "Connect bank" silently does nothing.
- **Where:** `src/plaid/useConnectedAccountFlow.ts:43-51`
- **Fix:** Read `error` from `usePlaidLink` and show it.
- **Checked:** Reproduced

### B35 Plaid accounts keep an editable starting balance

- **Problem:** Only Apple Wallet accounts are read-only. The next Plaid sync overwrites the resulting balance change.
- **Where:** `src/components/Account/EditAccountModal/Modal.tsx:49,128`
- **Fix:** Needs decision 2.
- **Checked:** Read only

### B36 Settings shows defaults as if saved while offline

- **Problem:** Opening Settings offline shows off/360/5. Saving while still offline sends those values on reconnect.
- **Where:** `src/components/Settings/SettingsView.tsx:11-21`
- **Fix:** Wait for data (`isPending`) and drop the default fallback.
- **Checked:** Reproduced

### B37 An invalid minute value blocks turning sync off

- **Problem:** Save fails on a disabled field.
- **Where:** `src/components/Settings/ProviderSyncCard.tsx:62-68,109,123`
- **Fix:** Restore the saved minutes when sync is switched off.
- **Checked:** Reproduced

### B38 The sync interval has no upper limit

- **Problem:** A value above the int32 maximum passes validation and is sent; the server is expected to reject it with a raw error.
- **Where:** `src/components/Settings/syncSettingsForm.ts:25-26,47-49`
- **Fix:** Add an upper bound.
- **Checked:** Partly reproduced

### B39 Error messages show the raw RPC code

- **Problem:** For example `[invalid_argument] name is required`.
- **Where:** `src/connectRPC/errors.ts:5-10`
- **Fix:** Return `rawMessage`.
- **Checked:** Reproduced

### B40 A second confirmed action is dropped

- **Problem:** Confirming unlink or take over on another row while one is running does nothing, and the first finishing can close the newer dialog.
- **Where:** `ios/OpenPersonalFinance/Features/Accounts/AccountsView.swift:115,137`, `AccountsModel.swift:154,212`
- **Fix:** Delete lines 115 and 137, and disable row actions while `isMutating`.
- **Checked:** Partly reproduced

### B41 A reload after unlinking is skipped if one is already running

- **Problem:** The old row stays. Narrow timing window.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/Features/Accounts/AccountsModel.swift:69,168-169`
- **Fix:** Queue one more load after a mutation.
- **Checked:** Reproduced

### B42 Account detail shows Wallet read failures as "Transactions (0)"

- **Problem:** Three `try?` reads hide the error with no log.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/Features/Accounts/AccountDetailModel.swift:64-68`
- **Fix:** Keep the server data, but log and show the Wallet error.
- **Checked:** Reproduced

### B43 Onboarding may not notice access granted in iOS Settings

- **Problem:** Nothing reloads when the app returns to the foreground. iOS may restart the app on that change, which would hide it; needs a phone to check.
- **Where:** `ios/OpenPersonalFinance/Features/Onboarding/OnboardingView.swift:33-40,53`
- **Fix:** Reload when `scenePhase` becomes active.
- **Checked:** Read only

### B44 The privacy text is out of date

- **Problem:** It says nothing leaves the phone until a server is added, but the server is already added by then. If links survive, granting access starts syncing at once.
- **Where:** `ios/OpenPersonalFinance/Features/Onboarding/OnboardingView.swift:19-22`
- **Fix:** Reword so it stays true when existing links survive.
- **Checked:** Read only

### B45 A failed access check is reported as "Wallet Access Off"

- **Problem:** If a read fails with an unknown error and the status check also fails, the original error is lost.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/FinanceKitSource/FinanceKitDataSource.swift:116-118`
- **Fix:** Report no access only when the status check succeeds; otherwise log and return the original error.
- **Checked:** Read only

### B46 Debug builds accept some public hosts as local

- **Problem:** `http://10.0.0.1.evil.com` passes the check. iOS network security should still block the request.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/Domain/EndpointURL.swift:83-87`
- **Fix:** Require exactly four labels, all numeric.
- **Checked:** Reproduced

### B47 Debug builds reject the IPv6 loopback address

- **Problem:** The host comes back as `[::1]`, so the check never matches.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/Domain/EndpointURL.swift:80`
- **Fix:** Compare with `[::1]` or drop the clause.
- **Checked:** Reproduced

### B48 "API Key Rejected" stays after saving a working key

- **Problem:** It clears on the next sync.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/Features/Accounts/SyncStatusModel.swift:138-146`
- **Fix:** Clear the last result, or sync, when settings are saved.
- **Checked:** Reproduced

### B49 A failed sync-frequency save leaves the new schedule running

- **Problem:** The screen reverts but background delivery does not until relaunch.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/Features/Settings/SyncFrequencyModel.swift:62-73`
- **Fix:** Save first, then apply. Assert the applied schedule in the test.
- **Checked:** Reproduced

### B50 A connection test result can appear next to untested text

- **Problem:** Editing the URL or key during the test still shows the old result.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/Features/Settings/SettingsModel.swift:225-238`
- **Fix:** Discard the result if the inputs changed.
- **Checked:** Reproduced

### B51 Changing server keeps the old pause state and call log

- **Problem:** The prompt described in `docs/plan/phase-9-hardening.md:42` does not exist, although P9-A1 is ticked. An already linked account can stay paused on the new server until Sync Now.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/Features/Settings/SettingsModel.swift:180-215`
- **Fix:** Clear the pause state on change, or correct the doc.
- **Checked:** Read only

### B52 Full Resync drops a sample transaction

- **Problem:** The sample snapshot does not match its own change history. Simulator and debug fake data only.
- **Where:** `ios/OpenPersonalFinanceKit/Sources/Fakes/WalletSample.swift:59-68`
- **Fix:** Make the snapshot match the state after the second chunk.
- **Checked:** Reproduced

### B53 The web proto check misses new generated files

- **Problem:** `git diff` ignores untracked files, and output for removed protos is never cleaned.
- **Where:** `.github/workflows/proto.yaml:35-36`, `buf.gen.yaml`
- **Fix:** Also fail on `git status --porcelain`, and set `clean: true`. `ios.yml:33-36` shows the pattern.
- **Checked:** Partly reproduced
