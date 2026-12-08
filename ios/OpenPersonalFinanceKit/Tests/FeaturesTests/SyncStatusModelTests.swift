import Domain
import Fakes
import Features
import Foundation
import Testing

struct SyncStatusModelTests {
    private static let start = Date(timeIntervalSince1970: 1_770_000_000)
    private static let accountA = UUID()
    private static let accountB = UUID()

    @Test("syncNow runs with manual trigger and records per-account completed counts")
    func syncNowRecordsCompletedCounts() async {
        let runner = FakeSyncRunner(
            result: SyncRunResult(
                status: .completed,
                inserted: 4,
                updated: 1,
                deleted: 0,
                unchanged: 10,
                accountCounts: [
                    Self.accountA: SyncRunResult.AccountCounts(inserted: 4, updated: 1, unchanged: 5),
                    Self.accountB: SyncRunResult.AccountCounts(unchanged: 5),
                ]
            )
        )
        let callLog = InMemoryCallLogStore()
        let model = SyncStatusModel(runner: runner, callLog: callLog, now: { Self.start })

        await model.syncNow()

        let triggers = await runner.triggers
        #expect(triggers == [.manual])
        #expect(model.isSyncing == false)
        #expect(model.lastSyncAt == Self.start)
        #expect(model.banner == nil)
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountA, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "4 added, 1 updated", tone: .positive)
        )
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountB, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "Up to Date", tone: .positive)
        )
    }

    @Test("Completed sync with zero changes shows Up to Date")
    func completedSyncWithNoChangesShowsUpToDate() async {
        let runner = FakeSyncRunner(
            result: SyncRunResult(status: .completed, inserted: 0, updated: 0, deleted: 0, unchanged: 5)
        )
        let model = SyncStatusModel(runner: runner, callLog: InMemoryCallLogStore(), now: { Self.start })

        await model.syncNow()

        #expect(
            model.accountStatus(financeKitAccountID: Self.accountA, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "Up to Date", tone: .positive)
        )
    }

    @Test("syncAccount syncs only that account and scopes a completed result to its row")
    func syncAccountScopesResultToItsRow() async {
        let runner = FakeSyncRunner(
            result: SyncRunResult(
                status: .completed,
                inserted: 3,
                accountCounts: [Self.accountA: SyncRunResult.AccountCounts(inserted: 3)]
            )
        )
        let model = SyncStatusModel(runner: runner, callLog: InMemoryCallLogStore(), now: { Self.start })

        await model.syncAccount(financeKitAccountID: Self.accountA)

        #expect(await runner.syncedAccountIDs == [Self.accountA])
        #expect(await runner.triggers.isEmpty)
        #expect(model.lastSyncAt == Self.start)
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountA, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "3 added", tone: .positive)
        )
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountB, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "Syncing", tone: .positive)
        )
    }

    @Test("syncAccount failures reach the banner")
    func syncAccountFailureSetsBanner() async {
        let runner = FakeSyncRunner(result: SyncRunResult(status: .unauthenticated))
        let model = SyncStatusModel(runner: runner, callLog: InMemoryCallLogStore(), now: { Self.start })

        await model.syncAccount(financeKitAccountID: Self.accountA)

        #expect(model.banner == .unauthenticated)
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountB, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "API Key Rejected", tone: .error)
        )
    }

    @Test("syncAccount marks only its own row as syncing", .timeLimit(.minutes(1)))
    func syncAccountMarksOnlyItsRowSyncing() async {
        let runner = FakeSyncRunner(delay: .seconds(3600))
        let model = SyncStatusModel(runner: runner, callLog: InMemoryCallLogStore(), now: { Self.start })

        let sync = Task { await model.syncAccount(financeKitAccountID: Self.accountA) }
        while await runner.syncedAccountIDs.isEmpty {
            await Task.yield()
        }

        #expect(model.isSyncing)
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountA, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "Syncing…", tone: .neutral)
        )
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountB, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "Syncing", tone: .positive)
        )

        sync.cancel()
        await sync.value
        #expect(!model.isSyncing)
    }

    @Test("syncAccount still runs while a full sync is in progress", .timeLimit(.minutes(1)))
    func syncAccountRunsDuringFullSync() async {
        let runner = FakeSyncRunner(delay: .seconds(3600))
        let model = SyncStatusModel(runner: runner, callLog: InMemoryCallLogStore(), now: { Self.start })

        let full = Task { await model.syncNow() }
        while await runner.triggers.isEmpty {
            await Task.yield()
        }
        let account = Task { await model.syncAccount(financeKitAccountID: Self.accountA) }
        while await runner.syncedAccountIDs.isEmpty {
            await Task.yield()
        }

        #expect(await runner.syncedAccountIDs == [Self.accountA])

        full.cancel()
        account.cancel()
        await full.value
        await account.value
    }

    @Test("syncOnForeground throttles within 10 seconds and runs again after 10 seconds")
    func foregroundSyncThrottling() async {
        let runner = FakeSyncRunner(result: SyncRunResult(status: .completed))
        var currentTime = Self.start
        let model = SyncStatusModel(
            runner: runner,
            callLog: InMemoryCallLogStore(),
            now: { currentTime }
        )

        await model.syncOnForeground()
        currentTime = Self.start.addingTimeInterval(9)
        await model.syncOnForeground()
        currentTime = Self.start.addingTimeInterval(10)
        await model.syncOnForeground()

        let triggers = await runner.triggers
        #expect(triggers == [.foreground, .foreground])
    }

    @Test("Manual sync resets the 10-second foreground throttle window")
    func manualSyncResetsForegroundThrottle() async {
        let runner = FakeSyncRunner(result: SyncRunResult(status: .completed))
        var currentTime = Self.start
        let model = SyncStatusModel(
            runner: runner,
            callLog: InMemoryCallLogStore(),
            now: { currentTime }
        )

        await model.syncNow()
        currentTime = Self.start.addingTimeInterval(5)
        await model.syncOnForeground()

        let triggers = await runner.triggers
        #expect(triggers == [.manual])
    }

    @Test("Unauthenticated result shows unauthenticated banner and error row status")
    func unauthenticatedBannerAndStatus() async {
        let runner = FakeSyncRunner(result: SyncRunResult(status: .unauthenticated))
        let model = SyncStatusModel(runner: runner, callLog: InMemoryCallLogStore(), now: { Self.start })

        await model.syncNow()

        #expect(model.banner == .unauthenticated)
        #expect(model.lastSyncAt == nil)
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountA, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "API Key Rejected", tone: .error)
        )
    }

    @Test("NotAuthorized result shows notAuthorized banner and error row status")
    func notAuthorizedBannerAndStatus() async {
        let runner = FakeSyncRunner(result: SyncRunResult(status: .notAuthorized))
        let model = SyncStatusModel(runner: runner, callLog: InMemoryCallLogStore(), now: { Self.start })

        await model.syncNow()

        #expect(model.banner == .notAuthorized)
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountA, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "Wallet Access Off", tone: .error)
        )
    }

    @Test("Deferred result shows Will Retry when unreachable for less than 24 hours")
    func deferredWithin24HoursDoesNotShowBanner() async {
        let runner = FakeSyncRunner(result: SyncRunResult(status: .deferred))
        let callLog = InMemoryCallLogStore(entries: [
            APICallEntry(
                date: Self.start.addingTimeInterval(-23 * 60 * 60),
                method: "ListAccounts",
                durationMs: 100,
                outcome: .unreachable,
                summary: "unreachable"
            )
        ])
        let model = SyncStatusModel(runner: runner, callLog: callLog, now: { Self.start })

        await model.syncNow()

        #expect(model.banner == nil)
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountA, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "Will Retry", tone: .warning)
        )
    }

    @Test("Unreachable for more than 24 hours shows unreachable banner")
    func unreachableOver24HoursShowsBanner() async {
        let runner = FakeSyncRunner(result: SyncRunResult(status: .deferred))
        let callLog = InMemoryCallLogStore(entries: [
            APICallEntry(
                date: Self.start.addingTimeInterval(-26 * 60 * 60),
                method: "ListAccounts",
                durationMs: 50,
                outcome: .success,
                summary: "1 account(s)"
            ),
            APICallEntry(
                date: Self.start.addingTimeInterval(-25 * 60 * 60),
                method: "ListAccounts",
                durationMs: 100,
                outcome: .unreachable,
                summary: "unreachable"
            ),
            APICallEntry(
                date: Self.start,
                method: "ListAccounts",
                durationMs: 100,
                outcome: .unreachable,
                summary: "unreachable"
            ),
        ])
        let model = SyncStatusModel(runner: runner, callLog: callLog, now: { Self.start })

        await model.load()

        #expect(model.banner == .unreachableOver24Hours)
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountA, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "Server Unreachable", tone: .error)
        )

        await model.syncNow()
        #expect(model.banner == .unreachableOver24Hours)
    }

    @Test("Successful sync clears prior banner")
    func successfulSyncClearsBanner() async {
        let runner = FakeSyncRunner(results: [
            SyncRunResult(status: .unauthenticated),
            SyncRunResult(
                status: .completed,
                inserted: 2,
                accountCounts: [Self.accountA: SyncRunResult.AccountCounts(inserted: 2)]
            ),
        ])
        let model = SyncStatusModel(runner: runner, callLog: InMemoryCallLogStore(), now: { Self.start })

        await model.syncNow()
        #expect(model.banner == .unauthenticated)

        await model.syncNow()
        #expect(model.banner == nil)
        #expect(
            model.accountStatus(financeKitAccountID: Self.accountA, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "2 added", tone: .positive)
        )
    }
}
