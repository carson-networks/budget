# Follow-ups

Unscheduled follow-up work carried over from the FinanceKit and pull-based sync projects. Each item should be scoped before implementation.

## Sync & Server

- **Overdue catch-up after restart:** Run a scheduled sync shortly after `budget-server` startup if an enabled provider's interval has already elapsed (currently the scheduler waits a full interval after start).
- **Credit card payment metadata:** Store and display `creditInformation` due date, minimum payment, and overdue amount alongside `credit_limit`.
- **MCC-based default categorization:** Feed stored `financekit_transaction_links.merchant_category_code` into default category rules.
- **Non-USD accounts:** Support multi-currency accounts and `foreignCurrencyAmount`.
- **CSV / OFX statement upload:** Push-based import path for institutions neither Plaid nor FinanceKit cover.
- **Sync staleness alerting & ops docs:** Server-side alert when no FinanceKit account has synced in 48 hours, plus key-rotation and phone-replacement notes in `budget-stack` / `infra-prod`.

## FinanceKit & iOS

- **QR code pairing:** Generate a QR code in the web **API keys** view containing the `/api` endpoint and newly created key so the iOS app can scan it during setup.
- **Read-only budget views in iOS:** Month summary and transactions needing review in the app (blocked on auth for web RPCs).
- **Home-screen widget:** Show last sync time and account balances.
- **App Store release:** Ship via the App Store instead of TestFlight to eliminate the 90-day build expiry.
- **Biometric / passcode gate:** Optional `LocalAuthentication` lock on Diagnostics or app launch.
- **APNs silent push:** Server-requested FinanceKit sync (`RegisterPushToken` + web UI Sync button for Apple Wallet accounts).
- **Local stale-sync notifications:** `UserNotifications` alert on device if server-side uptime alerts prove insufficient.

## Auth & Platform

- **Web RPC authentication & user settings:** Add authentication to web Connect services, add the `users` table + `user_settings.user_id` foreign key (`ON DELETE CASCADE`), and expose `GetUserSettings` / `UpdateUserSettings` on `SettingsService`.
