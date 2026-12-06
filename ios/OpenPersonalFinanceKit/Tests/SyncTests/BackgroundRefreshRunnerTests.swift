import Domain
import Fakes
import Foundation
import Sync
import Testing

@Suite(.timeLimit(.minutes(1)))
struct BackgroundRefreshRunnerTests {
    @Test func runsWithBackgroundRefreshTrigger() async {
        let syncRunner = FakeSyncRunner()
        let runner = BackgroundRefreshRunner(syncRunner: syncRunner)

        await runner.run()

        #expect(await syncRunner.triggers == [.backgroundRefresh])
    }

    @Test func cancellingTaskCancelsSyncEngineAndPreservesCommittedToken() async throws {
        let account = WalletSample.accounts[0]
        let tx = WalletSample.transactions[account.id]![0]
        let (secondPushStarted, didStartSecondPush) = AsyncStream.makeStream(of: Void.self)
        let (engine, inner) = makeTwoChunkEngine(
            account: account,
            tx: tx,
            onSecondPush: {
                didStartSecondPush.yield()
                try await Task.sleep(for: .seconds(5))
            }
        )
        let runner = BackgroundRefreshRunner(syncRunner: engine)

        let task = Task { await runner.run() }
        for await _ in secondPushStarted { break }
        task.cancel()
        await task.value

        let firstToken = try #require(await inner.pushChangesCalls.first?.request.nextTransactionToken)
        #expect(await inner.syncState(for: account.id)?.transactionToken == firstToken)
    }

    @Test func exceedingRunBudgetCancelsSyncEngineAndPreservesCommittedToken() async throws {
        let account = WalletSample.accounts[0]
        let tx = WalletSample.transactions[account.id]![0]
        let (engine, inner) = makeTwoChunkEngine(
            account: account,
            tx: tx,
            onSecondPush: { try await Task.sleep(for: .seconds(5)) }
        )
        let runner = BackgroundRefreshRunner(syncRunner: engine, runBudget: .milliseconds(50))

        await runner.run()

        let firstToken = try #require(await inner.pushChangesCalls.first?.request.nextTransactionToken)
        #expect(await inner.syncState(for: account.id)?.transactionToken == firstToken)
    }

    private func makeTwoChunkEngine(
        account: WalletAccount,
        tx: WalletTransaction,
        onSecondPush: @escaping @Sendable () async throws -> Void
    ) -> (SyncEngine, FakeBudgetAPI) {
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [
                account.id: [
                    WalletTransactionChunk(inserted: [tx], newToken: Data([0x01])),
                    WalletTransactionChunk(inserted: [tx], newToken: Data([0x02])),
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
        let api = DelayedSecondPushBudgetAPI(inner: inner, onSecondPush: onSecondPush)
        let settings = InMemorySettingsStore(
            settings: ServerSettings(endpoint: URL(string: "https://budget.example.com/api")!, apiKey: "secret")
        )
        return (SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api), inner)
    }
}

private actor DelayedSecondPushBudgetAPI: BudgetAPI {
    private let inner: FakeBudgetAPI
    private let onSecondPush: @Sendable () async throws -> Void
    private var pushCount = 0

    init(inner: FakeBudgetAPI, onSecondPush: @escaping @Sendable () async throws -> Void) {
        self.inner = inner
        self.onSecondPush = onSecondPush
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
            try await onSecondPush()
        }
        return try await inner.pushChanges(endpoint: endpoint, apiKey: apiKey, request: request)
    }

    func resetAccountSync(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws -> Int64 {
        try await inner.resetAccountSync(endpoint: endpoint, apiKey: apiKey, financeKitAccountID: financeKitAccountID)
    }
}
