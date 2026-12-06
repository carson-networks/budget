import Domain
import Fakes
import Foundation
import Sync
import Testing

@Suite(.timeLimit(.minutes(1)))
struct WakeCoordinatorTests {
    @Test func aSecondWakeWaitsForTheOneInFlight() async throws {
        let coordinator = WakeCoordinator()
        let events = Events()
        let gate = Gate()
        let (started, didStart) = AsyncStream.makeStream(of: Void.self)

        async let first: Void = coordinator.run {
            await events.record("first started")
            didStart.yield()
            await gate.wait()
            await events.record("first finished")
        }
        for await _ in started { break }
        async let second: Void = coordinator.run { await events.record("second") }

        try await Task.sleep(for: .milliseconds(50))
        #expect(await events.all == ["first started"])

        await gate.open()
        await first
        await second
        #expect(await events.all == ["first started", "first finished", "second"])
    }

    @Test func cancelAllCancelsAWakeAndWaitsForItsCleanup() async {
        let coordinator = WakeCoordinator(gracePeriod: .seconds(30))
        let events = Events()
        let (started, didStart) = AsyncStream.makeStream(of: Void.self)

        async let wake: Void = coordinator.run {
            didStart.yield()
            try? await Task.sleep(for: .seconds(60))
            await events.record(Task.isCancelled ? "cleaned up after cancel" : "finished")
        }
        for await _ in started { break }

        await coordinator.cancelAll()
        #expect(await events.all == ["cleaned up after cancel"])
        await wake
    }

    @Test func cancelAllStopsWaitingAfterTheGracePeriod() async {
        let coordinator = WakeCoordinator(gracePeriod: .milliseconds(100))
        let gate = Gate()
        let (started, didStart) = AsyncStream.makeStream(of: Void.self)

        async let wake: Void = coordinator.run {
            didStart.yield()
            await gate.wait()
        }
        for await _ in started { break }

        await coordinator.cancelAll()
        #expect(await gate.isOpen == false)

        await gate.open()
        await wake
    }

    @Test func cancellingTheCallerCancelsTheWake() async {
        let coordinator = WakeCoordinator()
        let events = Events()
        let (started, didStart) = AsyncStream.makeStream(of: Void.self)

        let caller = Task {
            await coordinator.run {
                didStart.yield()
                try? await Task.sleep(for: .seconds(60))
                await events.record(Task.isCancelled ? "cancelled" : "finished")
            }
        }
        for await _ in started { break }

        caller.cancel()
        await caller.value
        #expect(await events.all == ["cancelled"])
    }

    @Test func cancelAllAwaitsInFlightSyncLoggingCleanup() async {
        let coordinator = WakeCoordinator(gracePeriod: .seconds(5))
        let callLog = InMemoryCallLogStore()
        let (listStarted, didStartList) = AsyncStream.makeStream(of: Void.self)
        let inner = DelayedListAccountsBudgetAPI(
            inner: FakeBudgetAPI(),
            onListAccounts: {
                didStartList.yield()
                try? await Task.sleep(for: .milliseconds(30))
            }
        )
        let api = LoggingBudgetAPI(inner: inner, callLog: callLog)
        let settings = InMemorySettingsStore(
            settings: ServerSettings(endpoint: URL(string: "https://budget.example.com/api")!, apiKey: "secret")
        )
        let engine = SyncEngine(settingsStore: settings, financeData: FakeFinanceDataSource.sample(), budgetAPI: api)

        async let wake: Void = coordinator.run {
            _ = await engine.run(trigger: .backgroundDelivery)
        }
        for await _ in listStarted { break }

        await coordinator.cancelAll()
        await wake
        let entries = await callLog.entries()
        #expect(!entries.isEmpty)
    }

    @Test func wakeTimeoutCancelsWakeAndPreservesLastCommittedToken() async throws {
        let coordinator = WakeCoordinator()
        let account = WalletSample.accounts[0]
        let tx = WalletSample.transactions[account.id]![0]
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [
                account.id: [
                    WalletTransactionChunk(inserted: [tx], newToken: Data()),
                    WalletTransactionChunk(inserted: [tx], newToken: Data()),
                ]
            ]
        )
        let budgetAccount = BudgetAccount(
            id: UUID(),
            name: account.displayName,
            type: account.budgetAccountType,
            subType: account.budgetAccountSubType.rawValue,
            financeKitAccountIDs: [account.id],
            ownerKeyName: "This Phone",
            ownedByCaller: true,
            syncStates: [AccountSyncState(financeKitAccountID: account.id, syncVersion: 1)]
        )
        let inner = FakeBudgetAPI(accounts: [budgetAccount])
        let api = SlowSecondPushBudgetAPI(inner: inner)
        let settings = InMemorySettingsStore(
            settings: ServerSettings(endpoint: URL(string: "https://budget.example.com/api")!, apiKey: "secret")
        )
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        await coordinator.run(timeout: .milliseconds(50)) {
            _ = await engine.run(trigger: .backgroundDelivery)
        }

        let firstToken = try #require(await inner.pushChangesCalls.first?.request.nextTransactionToken)
        #expect(await inner.syncState(for: account.id)?.transactionToken == firstToken)
    }
}

private actor SlowSecondPushBudgetAPI: BudgetAPI {
    private let inner: FakeBudgetAPI
    private var pushCount = 0

    init(inner: FakeBudgetAPI) {
        self.inner = inner
    }

    func getStatus(endpoint: URL, apiKey: String) async throws -> ServerStatus {
        try await inner.getStatus(endpoint: endpoint, apiKey: apiKey)
    }

    func listAccounts(endpoint: URL, apiKey: String) async throws -> [BudgetAccount] {
        try await inner.listAccounts(endpoint: endpoint, apiKey: apiKey)
    }

    func linkAccount(endpoint: URL, apiKey: String, link: AccountLink) async throws -> UUID {
        try await inner.linkAccount(endpoint: endpoint, apiKey: apiKey, link: link)
    }

    func unlinkAccount(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws {
        try await inner.unlinkAccount(endpoint: endpoint, apiKey: apiKey, financeKitAccountID: financeKitAccountID)
    }

    func pushChanges(endpoint: URL, apiKey: String, request: PushChangesRequest) async throws -> PushChangesResult {
        pushCount += 1
        if pushCount >= 2 {
            try await Task.sleep(for: .seconds(5))
        }
        return try await inner.pushChanges(endpoint: endpoint, apiKey: apiKey, request: request)
    }

    func resetAccountSync(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws -> Int64 {
        try await inner.resetAccountSync(endpoint: endpoint, apiKey: apiKey, financeKitAccountID: financeKitAccountID)
    }
}

private actor DelayedListAccountsBudgetAPI: BudgetAPI {
    private let inner: FakeBudgetAPI
    private let onListAccounts: @Sendable () async -> Void

    init(inner: FakeBudgetAPI, onListAccounts: @escaping @Sendable () async -> Void) {
        self.inner = inner
        self.onListAccounts = onListAccounts
    }

    func getStatus(endpoint: URL, apiKey: String) async throws -> ServerStatus {
        try await inner.getStatus(endpoint: endpoint, apiKey: apiKey)
    }

    func listAccounts(endpoint: URL, apiKey: String) async throws -> [BudgetAccount] {
        await onListAccounts()
        return try await inner.listAccounts(endpoint: endpoint, apiKey: apiKey)
    }

    func linkAccount(endpoint: URL, apiKey: String, link: AccountLink) async throws -> UUID {
        try await inner.linkAccount(endpoint: endpoint, apiKey: apiKey, link: link)
    }

    func unlinkAccount(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws {
        try await inner.unlinkAccount(endpoint: endpoint, apiKey: apiKey, financeKitAccountID: financeKitAccountID)
    }

    func pushChanges(endpoint: URL, apiKey: String, request: PushChangesRequest) async throws -> PushChangesResult {
        try await inner.pushChanges(endpoint: endpoint, apiKey: apiKey, request: request)
    }

    func resetAccountSync(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws -> Int64 {
        try await inner.resetAccountSync(endpoint: endpoint, apiKey: apiKey, financeKitAccountID: financeKitAccountID)
    }
}

private actor Events {
    private(set) var all: [String] = []

    func record(_ event: String) {
        all.append(event)
    }
}

// Ignores cancellation, like work that never checks for it.
private actor Gate {
    private(set) var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        for waiter in waiters {
            waiter.resume()
        }
        waiters = []
    }
}
