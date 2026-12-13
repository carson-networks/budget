import Domain
import Fakes
import Foundation
import Sync
import Synchronization
import Testing

struct SyncEngineTests {
    private let endpoint = URL(string: "https://budget.example.com/api")!

    private func makeTransaction(accountID: UUID, index: Int) -> WalletTransaction {
        WalletTransaction(
            id: UUID(),
            accountID: accountID,
            amount: Decimal(index + 1),
            currencyCode: "USD",
            creditDebitIndicator: .debit,
            transactionDescription: "Merchant \(index)",
            originalTransactionDescription: "MERCHANT \(index)",
            merchantName: "Merchant \(index)",
            transactionType: .pointOfSale,
            status: .booked,
            transactionDate: Date(timeIntervalSince1970: TimeInterval(1_770_000_000 + index))
        )
    }

    private func makeTransactions(accountID: UUID, count: Int) -> [WalletTransaction] {
        (0..<count).map { makeTransaction(accountID: accountID, index: $0) }
    }

    private func makeLinkedBudgetAccount(
        walletAccount: WalletAccount,
        ownedByCaller: Bool = true,
        syncVersion: Int64 = 0,
        transactionToken: Data? = nil
    ) -> BudgetAccount {
        BudgetAccount(
            id: UUID(),
            name: walletAccount.displayName,
            type: walletAccount.budgetAccountType,
            subType: walletAccount.budgetAccountSubType.rawValue,
            financeKitAccountIDs: [walletAccount.id],
            ownerKeyName: ownedByCaller ? "This Phone" : "Other Phone",
            ownedByCaller: ownedByCaller,
            syncStates: ownedByCaller
                ? [
                    AccountSyncState(
                        financeKitAccountID: walletAccount.id,
                        transactionToken: transactionToken,
                        syncVersion: syncVersion
                    )
                ]
                : []
        )
    }

    @Test("Exits quietly when settings are not configured")
    func unconfiguredExitsQuietly() async {
        let settings = InMemorySettingsStore()
        let financeData = FakeFinanceDataSource.sample()
        let api = FakeBudgetAPI()
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let result = await engine.run(trigger: .backgroundRefresh)

        #expect(result == SyncRunResult(status: .notConfigured))
        #expect(await api.statusCalls.isEmpty)
        #expect(await api.listAccountsCalls.isEmpty)
        #expect(await api.pushChangesCalls.isEmpty)
    }

    @Test("Sample run pushes expected batches with no GetStatus call and second run sends nothing")
    func sampleRunAndIdempotentSecondRun() async throws {
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let financeData = FakeFinanceDataSource.sample()
        let budgetAccounts = WalletSample.accounts.map { makeLinkedBudgetAccount(walletAccount: $0) }
        let api = FakeBudgetAPI(accounts: budgetAccounts)
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let first = await engine.run(trigger: .backgroundDelivery)
        #expect(first.status == .completed)
        #expect(first.inserted == 5)
        #expect(first.accountCounts[WalletSample.accounts[0].id]?.inserted == 4)
        #expect(first.accountCounts[WalletSample.accounts[1].id]?.inserted == 1)
        #expect(await api.statusCalls.isEmpty)
        #expect(await api.listAccountsCalls.count == 1)

        let firstPushCount = await api.pushChangesCalls.count
        #expect(firstPushCount == 4)

        let second = await engine.run(trigger: .backgroundDelivery)
        #expect(second == SyncRunResult(status: .completed))
        #expect(await api.listAccountsCalls.count == 2)
        #expect(await api.pushChangesCalls.count == firstPushCount + WalletSample.accounts.count)
    }

    @Test("Multi-chunk progression commits chunk 1 token so next run starts at chunk 2")
    func multiChunkProgressionCommitsCompletedChunk() async throws {
        let account = WalletSample.accounts[0]
        let fullChunk = makeTransactions(accountID: account.id, count: 500)
        let tx2 = makeTransaction(accountID: account.id, index: 500)
        let chunks = [
            WalletTransactionChunk(inserted: fullChunk, newToken: Data()),
            WalletTransactionChunk(inserted: [tx2], newToken: Data()),
        ]
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [account.id: chunks]
        )
        let api = FakeBudgetAPI(accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 1)])
        await api.queuePushChangesErrors([nil, .unreachable("offline")])

        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let first = await engine.run(trigger: .backgroundRefresh)
        #expect(first.status == .deferred)
        #expect(first.inserted == 500)
        let stateAfterFailure = try #require(await api.syncState(for: account.id))
        #expect(stateAfterFailure.transactionToken != nil)
        #expect(stateAfterFailure.syncVersion == 2)

        let callsBeforeRetry = await api.pushChangesCalls.count
        let second = await engine.run(trigger: .backgroundRefresh)
        #expect(second.status == .completed)
        #expect(second.inserted == 1)
        let allCalls = await api.pushChangesCalls
        #expect(allCalls.count == callsBeforeRetry + 2)
        #expect(allCalls[callsBeforeRetry].request.upserted.map(\.id) == [tx2.id])
        #expect(allCalls.last?.request.upserted.isEmpty == true)
    }

    @Test("Splits 1,200-transaction chunk into <=500 batches and recovers from mid-chunk failure without token drift")
    func splitsLargeChunkAndRecoversFromMidChunkFailure() async throws {
        let account = WalletSample.accounts[0]
        let transactions = (0..<1_200).map { makeTransaction(accountID: account.id, index: $0) }
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [account.id: [WalletTransactionChunk(inserted: transactions, newToken: Data())]]
        )
        let api = FakeBudgetAPI(accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 0)])
        await api.queuePushChangesErrors([nil, .unreachable("timeout")])

        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let first = await engine.run(trigger: .backgroundRefresh)
        #expect(first.status == .deferred)
        #expect(first.inserted == 500)

        let midFailureCalls = await api.pushChangesCalls
        #expect(midFailureCalls.count == 2)
        #expect(midFailureCalls[0].request.upserted.count == 500)
        #expect(midFailureCalls[0].request.nextTransactionToken == nil)
        #expect(midFailureCalls[1].request.upserted.count == 500)
        #expect(midFailureCalls[1].request.nextTransactionToken == nil)

        let stateAfterMidFailure = try #require(await api.syncState(for: account.id))
        #expect(stateAfterMidFailure.transactionToken == nil)
        #expect(stateAfterMidFailure.syncVersion == 1)

        let second = await engine.run(trigger: .backgroundRefresh)
        #expect(second.status == .completed)
        #expect(second.inserted == 700)
        #expect(second.unchanged == 500)

        let allCalls = await api.pushChangesCalls
        #expect(allCalls.count == 6)
        #expect(allCalls[2].request.nextTransactionToken == nil)
        #expect(allCalls[3].request.nextTransactionToken == nil)
        #expect(allCalls[4].request.upserted.count == 200)
        #expect(allCalls[4].request.nextTransactionToken != nil)

        let stored = await api.storedTransactions(for: account.id)
        #expect(stored.count == 1_200)
    }

    @Test("Merges small chunks into batches of 500 and resumes from the last flushed chunk")
    func mergesSmallChunksIntoBatches() async throws {
        let account = WalletSample.accounts[0]
        let transactions = makeTransactions(accountID: account.id, count: 600)
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [
                account.id: transactions.map { WalletTransactionChunk(inserted: [$0], newToken: Data()) }
            ]
        )
        let api = FakeBudgetAPI(accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 0)])
        await api.queuePushChangesErrors([nil, .unreachable("offline")])

        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let first = await engine.run(trigger: .backgroundRefresh)
        #expect(first.status == .deferred)
        #expect(first.inserted == 500)
        let firstCalls = await api.pushChangesCalls
        #expect(firstCalls.count == 2)
        #expect(firstCalls[0].request.upserted.map(\.id) == transactions.prefix(500).map(\.id))
        let firstToken = try #require(firstCalls[0].request.nextTransactionToken)
        #expect(await api.syncState(for: account.id)?.transactionToken == firstToken)

        let second = await engine.run(trigger: .backgroundRefresh)
        #expect(second.status == .completed)
        #expect(second.inserted == 100)
        #expect(second.unchanged == 0)
        let allCalls = await api.pushChangesCalls
        #expect(allCalls.count == 4)
        #expect(allCalls[2].request.upserted.map(\.id) == transactions.suffix(100).map(\.id))
        #expect(await api.storedTransactions(for: account.id).count == 600)
    }

    @Test("Merging chunks keeps only the latest change for each transaction")
    func mergingChunksKeepsLatestChange() async throws {
        let account = WalletSample.accounts[0]
        let kept = makeTransaction(accountID: account.id, index: 1)
        let removed = makeTransaction(accountID: account.id, index: 2)
        let updatedKept = WalletTransaction(
            id: kept.id,
            accountID: account.id,
            amount: Decimal(42),
            currencyCode: "USD",
            creditDebitIndicator: .debit,
            transactionDescription: "Merchant 1",
            originalTransactionDescription: "MERCHANT 1",
            merchantName: "Merchant 1",
            transactionType: .pointOfSale,
            status: .booked,
            transactionDate: kept.transactionDate
        )
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [
                account.id: [
                    WalletTransactionChunk(inserted: [kept, removed], newToken: Data()),
                    WalletTransactionChunk(updated: [updatedKept], deleted: [removed.id], newToken: Data()),
                ]
            ]
        )
        let api = FakeBudgetAPI(accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 0)])
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let result = await engine.run(trigger: .backgroundRefresh)
        #expect(result.status == .completed)

        let calls = await api.pushChangesCalls
        #expect(calls.count == 2)
        #expect(calls[0].request.upserted.map(\.id) == [kept.id])
        #expect(calls[0].request.upserted.first?.amount == Decimal(42))
        #expect(calls[0].request.deletedIDs == [removed.id])
        #expect(calls[0].request.nextTransactionToken != nil)
    }

    @Test("Aborted exits account quietly without failing the run")
    func abortedExitsAccountQuietly() async {
        let account1 = WalletSample.accounts[0]
        let account2 = WalletSample.accounts[1]
        let tx1 = makeTransaction(accountID: account1.id, index: 1)
        let tx2 = makeTransaction(accountID: account2.id, index: 2)
        let financeData = FakeFinanceDataSource(
            accounts: [account1, account2],
            transactionChunks: [
                account1.id: [WalletTransactionChunk(inserted: [tx1], newToken: Data())],
                account2.id: [WalletTransactionChunk(inserted: [tx2], newToken: Data())],
            ]
        )
        let api = FakeBudgetAPI(accounts: [
            makeLinkedBudgetAccount(walletAccount: account1, syncVersion: 1),
            makeLinkedBudgetAccount(walletAccount: account2, syncVersion: 1),
        ])
        await api.queuePushChangesErrors([.aborted, nil])

        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let result = await engine.run(trigger: .backgroundDelivery)
        #expect(result.status == .completed)
        #expect(result.inserted == 1)
        #expect(await api.storedTransactions(for: account2.id).map(\.id) == [tx2.id])
    }

    @Test("InvalidToken calls ResetAccountSync and restarts once from nil")
    func invalidTokenResetsAndRestartsOnce() async throws {
        let account = WalletSample.accounts[0]
        let tx = makeTransaction(accountID: account.id, index: 1)
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [account.id: [WalletTransactionChunk(inserted: [tx], newToken: Data())]]
        )
        let staleForeignToken = Data(#"{"position":1,"stream":"wrong"}"#.utf8)
        let api = FakeBudgetAPI(accounts: [
            makeLinkedBudgetAccount(walletAccount: account, syncVersion: 4, transactionToken: staleForeignToken)
        ])
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let result = await engine.run(trigger: .backgroundRefresh)
        #expect(result.status == .completed)
        #expect(result.inserted == 1)
        #expect(await api.resetAccountSyncCalls.count == 1)
        #expect(await api.resetAccountSyncCalls.first?.financeKitAccountID == account.id)

        let pushCalls = await api.pushChangesCalls
        #expect(pushCalls.count == 2)
        #expect(pushCalls[0].request.expectedSyncVersion == 5)
        #expect(pushCalls[1].request.expectedSyncVersion == 6)
        #expect(pushCalls[1].request.reconcileTransactionIDs != nil)
    }

    @Test("InvalidToken retry is guarded against infinite loops")
    func invalidTokenSingleRetryGuard() async {
        let account = WalletSample.accounts[0]
        let financeData = FakeFinanceDataSource(accounts: [account])
        await financeData.setInjectedChunkError(.invalidToken)
        let api = FakeBudgetAPI(accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 1)])
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let result = await engine.run(trigger: .backgroundRefresh)
        #expect(result.status == .deferred)
        #expect(await api.resetAccountSyncCalls.count == 1)
    }

    @Test("Offline ListAccounts leaves tokens untouched, logs failure in CallLog, and recovers")
    func offlineListAccountsLogsAndRecovers() async throws {
        let account = WalletSample.accounts[0]
        let tx = makeTransaction(accountID: account.id, index: 1)
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [account.id: [WalletTransactionChunk(inserted: [tx], newToken: Data())]]
        )
        let initialToken = Data("existing-token".utf8)
        let fakeAPI = FakeBudgetAPI(
            listAccountsResult: .failure(.unreachable("offline")),
            accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 2, transactionToken: initialToken)]
        )
        let callLog = InMemoryCallLogStore()
        let loggingAPI = LoggingBudgetAPI(inner: fakeAPI, callLog: callLog)
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: loggingAPI)

        let offlineResult = await engine.run(trigger: .backgroundRefresh)
        #expect(offlineResult.status == .deferred)
        #expect(await fakeAPI.syncState(for: account.id)?.transactionToken == initialToken)

        let entries = await callLog.entries()
        #expect(entries.count == 1)
        #expect(entries[0].method == "ListAccounts")
        #expect(entries[0].outcome == .unreachable)

        await fakeAPI.setListAccountsResult(.success([]))
        // Clear existing token so FakeHistoryToken starts from 0 for the recovery check.
        _ = try await fakeAPI.resetAccountSync(endpoint: endpoint, apiKey: "secret", financeKitAccountID: account.id)
        let recoveredResult = await engine.run(trigger: .backgroundRefresh)
        #expect(recoveredResult.status == .completed)
        #expect(recoveredResult.inserted == 1)
    }

    @Test("Unauthenticated ListAccounts stops immediately")
    func unauthenticatedStopsImmediately() async {
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "bad-key"))
        let financeData = FakeFinanceDataSource.sample()
        let api = FakeBudgetAPI(listAccountsResult: .failure(.unauthenticated))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let result = await engine.run(trigger: .backgroundDelivery)
        #expect(result.status == .unauthenticated)
        #expect(await api.pushChangesCalls.isEmpty)
    }

    @Test("Concurrent run calls are serialized")
    func concurrentRunsAreSerialized() async {
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let financeData = FakeFinanceDataSource.sample()
        let budgetAccounts = WalletSample.accounts.map { makeLinkedBudgetAccount(walletAccount: $0) }
        let api = FakeBudgetAPI(accounts: budgetAccounts)
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        async let first = engine.run(trigger: .backgroundDelivery)
        async let second = engine.run(trigger: .backgroundRefresh)
        let (r1, r2) = await (first, second)

        #expect(r1.status == .completed)
        #expect(r2.status == .completed)
        #expect(r1.inserted + r2.inserted == 7)
        #expect(r1.inserted == 0 || r2.inserted == 0)
    }

    @Test("Trailing snapshot push runs on 0-transaction runs and sends credit limit only for liability accounts")
    func trailingPushSendsBalanceAndLiabilityCreditLimit() async throws {
        let card = WalletSample.accounts[0]
        let cash = WalletSample.accounts[1]
        let cardBalance = try #require(WalletSample.balances[card.id])
        let cashBalance = try #require(WalletSample.balances[cash.id])
        let financeData = FakeFinanceDataSource(
            accounts: [card, cash],
            balances: [card.id: cardBalance, cash.id: cashBalance]
        )
        let api = FakeBudgetAPI(accounts: [
            makeLinkedBudgetAccount(walletAccount: card, syncVersion: 2),
            makeLinkedBudgetAccount(walletAccount: cash, syncVersion: 4),
        ])
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let result = await engine.run(trigger: .manual)
        #expect(result.status == .completed)

        let calls = await api.pushChangesCalls
        #expect(calls.count == 2)

        let cardCall = try #require(calls.first { $0.request.financeKitAccountID == card.id })
        #expect(cardCall.request.expectedSyncVersion == 2)
        #expect(cardCall.request.balanceSnapshot?.booked?.amount == cardBalance.booked?.amount)
        #expect(cardCall.request.creditLimit == card.creditLimit)
        #expect(cardCall.request.reconcileTransactionIDs == nil)

        let cashCall = try #require(calls.first { $0.request.financeKitAccountID == cash.id })
        #expect(cashCall.request.expectedSyncVersion == 4)
        #expect(cashCall.request.balanceSnapshot?.available?.amount == cashBalance.available?.amount)
        #expect(cashCall.request.creditLimit == nil)
        #expect(cashCall.request.reconcileTransactionIDs == nil)
    }

    @Test("needsReconcile sends reconcileTransactionIDs only after all chunks finish, including after interruption")
    func needsReconcileDefersUntilAllChunksFinish() async throws {
        let account = WalletSample.accounts[0]
        let tx1 = makeTransaction(accountID: account.id, index: 1)
        let tx2 = makeTransaction(accountID: account.id, index: 2)
        let rejected = WalletTransaction(
            id: UUID(),
            accountID: account.id,
            amount: Decimal(99),
            currencyCode: "USD",
            creditDebitIndicator: .debit,
            transactionDescription: "Declined",
            originalTransactionDescription: "DECLINED",
            transactionType: .pointOfSale,
            status: .rejected,
            transactionDate: Date(timeIntervalSince1970: 1_770_000_100)
        )
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactions: [account.id: [tx1, tx2, rejected]],
            transactionChunks: [
                account.id: [
                    WalletTransactionChunk(
                        inserted: [tx1] + makeTransactions(accountID: account.id, count: 499),
                        newToken: Data()
                    ),
                    WalletTransactionChunk(inserted: [tx2], newToken: Data()),
                ]
            ]
        )
        let initialState = AccountSyncState(
            financeKitAccountID: account.id,
            transactionToken: nil,
            syncVersion: 3,
            needsReconcile: true
        )
        let budgetAccount = BudgetAccount(
            id: UUID(),
            name: account.displayName,
            type: account.budgetAccountType,
            subType: account.budgetAccountSubType.rawValue,
            financeKitAccountIDs: [account.id],
            ownerKeyName: "This Phone",
            ownedByCaller: true,
            syncStates: [initialState]
        )
        let api = FakeBudgetAPI(accounts: [budgetAccount])
        await api.queuePushChangesErrors([nil, .unreachable("offline")])

        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let interrupted = await engine.run(trigger: .manual)
        #expect(interrupted.status == .deferred)
        #expect(await api.syncState(for: account.id)?.needsReconcile == true)
        #expect(await api.pushChangesCalls.allSatisfy { $0.request.reconcileTransactionIDs == nil })

        let resumed = await engine.run(trigger: .manual)
        #expect(resumed.status == .completed)
        let trailing = try #require(await api.pushChangesCalls.last)
        #expect(Set(try #require(trailing.request.reconcileTransactionIDs)) == Set([tx1.id, tx2.id]))
        #expect(await api.syncState(for: account.id)?.needsReconcile == false)
    }

    @Test("resync calls ResetAccountSync then runs full sync with reconcile")
    func resyncResetsAndReplays() async throws {
        let account = WalletSample.accounts[0]
        let tx = makeTransaction(accountID: account.id, index: 1)
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            balances: [account.id: try #require(WalletSample.balances[account.id])],
            transactions: [account.id: [tx]],
            transactionChunks: [account.id: [WalletTransactionChunk(inserted: [tx], newToken: Data())]]
        )
        let api = FakeBudgetAPI(accounts: [
            makeLinkedBudgetAccount(walletAccount: account, syncVersion: 5, transactionToken: Data("old".utf8))
        ])
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let result = await engine.resync(financeKitAccountID: account.id)
        #expect(result.status == .completed)
        #expect(result.inserted == 1)
        #expect(await api.resetAccountSyncCalls.map(\.financeKitAccountID) == [account.id])

        let trailing = try #require(await api.pushChangesCalls.last)
        #expect(trailing.request.reconcileTransactionIDs == [tx.id])
        #expect(trailing.request.creditLimit == account.creditLimit)
        #expect(trailing.request.balanceSnapshot != nil)
    }

    @Test("syncAccount and resync only sync the requested account")
    func syncAccountAndResyncScopeToSingleAccount() async throws {
        let card = WalletSample.accounts[0]
        let savings = WalletSample.accounts[1]
        let financeData = FakeFinanceDataSource.sample()
        let api = FakeBudgetAPI(accounts: [
            makeLinkedBudgetAccount(walletAccount: card, syncVersion: 1),
            makeLinkedBudgetAccount(walletAccount: savings, syncVersion: 1),
        ])
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let syncResult = await engine.syncAccount(financeKitAccountID: card.id)
        #expect(syncResult.status == .completed)
        let syncPushes = await api.pushChangesCalls
        #expect(!syncPushes.isEmpty)
        #expect(syncPushes.allSatisfy { $0.request.financeKitAccountID == card.id })

        let resyncResult = await engine.resync(financeKitAccountID: savings.id)
        #expect(resyncResult.status == .completed)
        let allPushes = await api.pushChangesCalls
        let resyncPushes = Array(allPushes.dropFirst(syncPushes.count))
        #expect(!resyncPushes.isEmpty)
        #expect(resyncPushes.allSatisfy { $0.request.financeKitAccountID == savings.id })
    }

    private enum CancellationBoundary: Sendable {
        case betweenAccounts
        case betweenChunks
        case betweenBatches
        case beforeTrailingPush
    }

    @Test(
        "Cancellation stops on committed boundaries",
        arguments: [
            CancellationBoundary.betweenAccounts,
            .betweenChunks,
            .betweenBatches,
            .beforeTrailingPush,
        ]
    )
    private func cancellationStopsAtBoundary(_ boundary: CancellationBoundary) async throws {
        let card = WalletSample.accounts[0]
        let savings = WalletSample.accounts[1]
        let accounts: [WalletAccount]
        let chunksByAccount: [UUID: [WalletTransactionChunk]]
        let cancelAfterPushCount: Int

        switch boundary {
        case .betweenAccounts:
            accounts = [card, savings]
            chunksByAccount = [
                card.id: [
                    WalletTransactionChunk(inserted: [makeTransaction(accountID: card.id, index: 1)], newToken: Data())
                ],
                savings.id: [
                    WalletTransactionChunk(
                        inserted: [makeTransaction(accountID: savings.id, index: 2)], newToken: Data())
                ],
            ]
            cancelAfterPushCount = 2
        case .betweenChunks:
            accounts = [card]
            chunksByAccount = [
                card.id: [
                    WalletTransactionChunk(
                        inserted: makeTransactions(accountID: card.id, count: 500),
                        newToken: Data()
                    ),
                    WalletTransactionChunk(
                        inserted: [makeTransaction(accountID: card.id, index: 500)],
                        newToken: Data()
                    ),
                ]
            ]
            cancelAfterPushCount = 1
        case .betweenBatches:
            accounts = [card]
            let batchTransactions = (0..<1_200).map { makeTransaction(accountID: card.id, index: $0) }
            chunksByAccount = [card.id: [WalletTransactionChunk(inserted: batchTransactions, newToken: Data())]]
            cancelAfterPushCount = 1
        case .beforeTrailingPush:
            accounts = [card]
            chunksByAccount = [
                card.id: [
                    WalletTransactionChunk(inserted: [makeTransaction(accountID: card.id, index: 1)], newToken: Data())
                ]
            ]
            cancelAfterPushCount = 1
        }

        let financeData = FakeFinanceDataSource(
            accounts: accounts,
            balances: [card.id: try #require(WalletSample.balances[card.id])],
            transactionChunks: chunksByAccount
        )
        let inner = FakeBudgetAPI(accounts: accounts.map { makeLinkedBudgetAccount(walletAccount: $0, syncVersion: 1) })
        let taskBox = Mutex<Task<SyncRunResult, Never>?>(nil)
        let api = HookedBudgetAPI(inner: inner) { callIndex in
            if callIndex == cancelAfterPushCount {
                taskBox.withLock { $0?.cancel() }
            }
        }
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let task = Task { await engine.run(trigger: .backgroundDelivery) }
        taskBox.withLock { $0 = task }

        let result = await task.value
        #expect(result.status == .deferred)
        #expect(await inner.pushChangesCalls.count == cancelAfterPushCount)
        let cardToken = await inner.syncState(for: card.id)?.transactionToken
        switch boundary {
        case .betweenAccounts:
            #expect(cardToken != nil)
            #expect(await inner.syncState(for: savings.id)?.transactionToken == nil)
        case .betweenChunks, .beforeTrailingPush:
            #expect(cardToken == (await inner.pushChangesCalls.first?.request.nextTransactionToken))
        case .betweenBatches:
            #expect(cardToken == nil)
        }
    }

    @Test("Locked phone dataUnavailable ends the run quietly as deferred")
    func dataUnavailableReturnsDeferred() async {
        let financeData = FakeFinanceDataSource.sample()
        await financeData.setInjectedError(.dataUnavailable)
        let api = FakeBudgetAPI(accounts: WalletSample.accounts.map { makeLinkedBudgetAccount(walletAccount: $0) })
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let result = await engine.run(trigger: .backgroundDelivery)
        #expect(result == SyncRunResult(status: .deferred))
        #expect(await api.pushChangesCalls.isEmpty)
    }

    @Test("Concurrent app and extension engines coordinate safely via sync_version CAS")
    func concurrentAppAndExtensionEnginesSerializeThroughCAS() async throws {
        let account = WalletSample.accounts[0]
        let tx = makeTransaction(accountID: account.id, index: 1)
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [account.id: [WalletTransactionChunk(inserted: [tx], newToken: Data())]]
        )
        let inner = FakeBudgetAPI(accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 1)])
        let api = BarrierListAccountsBudgetAPI(inner: inner, barrier: TwoPartyBarrier())
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))

        let appEngine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)
        let extensionEngine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        async let appResult = appEngine.run(trigger: .foreground)
        async let extResult = extensionEngine.run(trigger: .backgroundDelivery)
        let (first, second) = await (appResult, extResult)

        #expect(first.status == .completed)
        #expect(second.status == .completed)
        #expect(first.inserted + second.inserted == 1)
        #expect(await inner.storedTransactions(for: account.id).map(\.id) == [tx.id])
        #expect(await inner.syncState(for: account.id)?.transactionToken != nil)
    }

    @Test func skipsRemovedWalletAccountWithoutPushing() async {
        let missingFKID = UUID()
        let presentAccount = WalletAccount(
            id: UUID(),
            displayName: "Apple Card",
            institutionName: "Apple",
            kind: .liability,
            currencyCode: "USD"
        )
        let settings = InMemorySettingsStore(
            settings: ServerSettings(endpoint: endpoint, apiKey: "test-key")
        )
        let source = FakeFinanceDataSource(accounts: [presentAccount])
        let api = FakeBudgetAPI(
            listAccountsResult: .success([
                BudgetAccount(
                    id: UUID(),
                    name: "Removed Card",
                    type: .creditCards,
                    subType: "apple_card",
                    financeKitAccountIDs: [missingFKID],
                    ownerKeyName: "This Phone",
                    ownedByCaller: true
                ),
                makeLinkedBudgetAccount(walletAccount: presentAccount),
            ]))
        let engine = SyncEngine(settingsStore: settings, financeData: source, budgetAPI: api)

        let result = await engine.run(trigger: .foreground)

        #expect(result.status == .completed)
        let pushes = await api.pushChangesCalls.map(\.request)
        #expect(!pushes.contains { $0.financeKitAccountID == missingFKID })
        #expect(pushes.contains { $0.financeKitAccountID == presentAccount.id })
    }

    @Test func pausesAccountAfterThreeConsecutiveInvalidArgumentFailuresAndClearsOnManualSync() async throws {
        let badAccount = WalletAccount(
            id: UUID(),
            displayName: "Bad Card",
            institutionName: "Apple",
            kind: .liability,
            currencyCode: "USD"
        )
        let goodAccount = WalletAccount(
            id: UUID(),
            displayName: "Apple Cash",
            institutionName: "Apple",
            kind: .asset,
            currencyCode: "USD"
        )
        let settings = InMemorySettingsStore(
            settings: ServerSettings(endpoint: endpoint, apiKey: "test-key")
        )
        let source = FakeFinanceDataSource(accounts: [badAccount, goodAccount])
        let pauseStore = InMemoryPauseStateStore()
        let baseAPI = FakeBudgetAPI(
            listAccountsResult: .success([
                makeLinkedBudgetAccount(walletAccount: badAccount),
                makeLinkedBudgetAccount(walletAccount: goodAccount),
            ]))
        let api = FailingAccountPushBudgetAPI(inner: baseAPI, failingAccountID: badAccount.id, error: .invalidArgument)
        let engine = SyncEngine(
            settingsStore: settings,
            financeData: source,
            budgetAPI: api,
            pauseStateStore: pauseStore,
            appVersion: "1.0 (1)"
        )

        // Three automatic runs fail on badAccount without blocking goodAccount.
        for _ in 0..<3 {
            let result = await engine.run(trigger: .foreground)
            #expect(result.status == .completed)
        }
        #expect(try await pauseStore.pausedAccountIDs(appVersion: "1.0 (1)") == [badAccount.id])
        #expect(await api.pushCount(for: badAccount.id) == 3)
        #expect(await api.pushCount(for: goodAccount.id) == 3)

        // Fourth automatic run skips badAccount, still syncs goodAccount.
        let fourth = await engine.run(trigger: .backgroundDelivery)
        #expect(fourth.status == .completed)
        #expect(await api.pushCount(for: badAccount.id) == 3)
        #expect(await api.pushCount(for: goodAccount.id) == 4)

        // Manual sync clears pause and retries badAccount.
        await api.setShouldFail(false)
        let manual = await engine.run(trigger: .manual)
        #expect(manual.status == .completed)
        #expect(await api.pushCount(for: badAccount.id) == 4)
        #expect(try await pauseStore.pausedAccountIDs(appVersion: "1.0 (1)").isEmpty)
    }

    @Test func skipsRetiredLinkWhenSameAPIKeyWasTakenOverOnNewPhone() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let oldPhoneCard = try #require(walletAccounts.first { $0.kind == .liability })
        let activeSavings = try #require(walletAccounts.first { $0.kind == .asset })
        let newPhoneCardFKID = UUID()

        let api = FakeBudgetAPI(
            accounts: [
                BudgetAccount(
                    id: UUID(),
                    name: "Apple Card",
                    type: .creditCards,
                    subType: "apple_card",
                    financeKitAccountIDs: [oldPhoneCard.id, newPhoneCardFKID],
                    ownerKeyName: "My iPhone",
                    ownedByCaller: true,
                    syncStates: [AccountSyncState(financeKitAccountID: newPhoneCardFKID, syncVersion: 4)]
                ),
                makeLinkedBudgetAccount(walletAccount: activeSavings),
            ]
        )
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret-key"))
        let engine = SyncEngine(
            settingsStore: settings,
            financeData: source,
            budgetAPI: api
        )

        let result = await engine.run(trigger: .backgroundDelivery)

        #expect(result.status == .completed)
        let pushes = await api.pushChangesCalls
        let pushedAccountIDs = Set(pushes.map { $0.request.financeKitAccountID })
        #expect(!pushedAccountIDs.contains(oldPhoneCard.id))
        #expect(pushedAccountIDs.contains(activeSavings.id))
    }

    @Test func midRunTakeOverFailedPreconditionSkipsAccountAndContinuesOthers() async throws {
        let source = FakeFinanceDataSource.sample()
        let accounts = try await source.accounts()
        let takenOverAccount = try #require(accounts.first { $0.kind == .liability })
        let healthyAccount = try #require(accounts.first { $0.kind == .asset })

        let innerAPI = FakeBudgetAPI(
            accounts: [
                makeLinkedBudgetAccount(walletAccount: takenOverAccount),
                makeLinkedBudgetAccount(walletAccount: healthyAccount),
            ]
        )
        let api = FailingAccountPushBudgetAPI(
            inner: innerAPI,
            failingAccountID: takenOverAccount.id,
            error: .failedPrecondition
        )
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret-key"))
        let engine = SyncEngine(
            settingsStore: settings,
            financeData: source,
            budgetAPI: api
        )

        let result = await engine.run(trigger: .backgroundRefresh)

        #expect(result.status == .completed)
        let innerPushes = await innerAPI.pushChangesCalls
        #expect(innerPushes.allSatisfy { $0.request.financeKitAccountID == healthyAccount.id })
        #expect(!innerPushes.isEmpty)
    }
}

private actor FailingAccountPushBudgetAPI: BudgetAPI {
    private let inner: FakeBudgetAPI
    private let failingAccountID: UUID
    private let error: BudgetAPIError
    private var shouldFail = true
    private var counts: [UUID: Int] = [:]

    init(inner: FakeBudgetAPI, failingAccountID: UUID, error: BudgetAPIError) {
        self.inner = inner
        self.failingAccountID = failingAccountID
        self.error = error
    }

    func setShouldFail(_ value: Bool) {
        shouldFail = value
    }

    func pushCount(for accountID: UUID) -> Int {
        counts[accountID, default: 0]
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
        counts[request.financeKitAccountID, default: 0] += 1
        if shouldFail && request.financeKitAccountID == failingAccountID {
            throw error
        }
        return try await inner.pushChanges(endpoint: endpoint, apiKey: apiKey, request: request)
    }

    func resetAccountSync(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws -> Int64 {
        try await inner.resetAccountSync(endpoint: endpoint, apiKey: apiKey, financeKitAccountID: financeKitAccountID)
    }
}

private actor HookedBudgetAPI: BudgetAPI {
    private let inner: FakeBudgetAPI
    private let onPushComplete: @Sendable (Int) async -> Void
    private var pushCount = 0

    init(inner: FakeBudgetAPI, onPushComplete: @escaping @Sendable (Int) async -> Void) {
        self.inner = inner
        self.onPushComplete = onPushComplete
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
        let result = try await inner.pushChanges(endpoint: endpoint, apiKey: apiKey, request: request)
        pushCount += 1
        await onPushComplete(pushCount)
        return result
    }

    func resetAccountSync(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws -> Int64 {
        try await inner.resetAccountSync(endpoint: endpoint, apiKey: apiKey, financeKitAccountID: financeKitAccountID)
    }
}

private actor TwoPartyBarrier {
    private var arrived = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func arrive() async {
        arrived += 1
        if arrived >= 2 {
            for waiter in waiters {
                waiter.resume()
            }
            waiters = []
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }
}

private actor BarrierListAccountsBudgetAPI: BudgetAPI {
    private let inner: FakeBudgetAPI
    private let barrier: TwoPartyBarrier

    init(inner: FakeBudgetAPI, barrier: TwoPartyBarrier) {
        self.inner = inner
        self.barrier = barrier
    }

    func getStatus(endpoint: URL, apiKey: String) async throws -> ServerStatus {
        try await inner.getStatus(endpoint: endpoint, apiKey: apiKey)
    }

    func listAccounts(endpoint: URL, apiKey: String) async throws -> [BudgetAccount] {
        let accounts = try await inner.listAccounts(endpoint: endpoint, apiKey: apiKey)
        await barrier.arrive()
        return accounts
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
