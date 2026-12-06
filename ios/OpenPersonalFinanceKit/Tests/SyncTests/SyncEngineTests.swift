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
        #expect(first.inserted == 7)
        #expect(first.accountCounts[WalletSample.accounts[0].id]?.inserted == 6)
        #expect(first.accountCounts[WalletSample.accounts[1].id]?.inserted == 1)
        #expect(await api.statusCalls.isEmpty)
        #expect(await api.listAccountsCalls.count == 1)

        let firstPushCount = await api.pushChangesCalls.count
        #expect(firstPushCount == 5)

        let second = await engine.run(trigger: .backgroundDelivery)
        #expect(second == SyncRunResult(status: .completed))
        #expect(await api.listAccountsCalls.count == 2)
        #expect(await api.pushChangesCalls.count == firstPushCount + WalletSample.accounts.count)
    }

    @Test("Multi-chunk progression commits chunk 1 token so next run starts at chunk 2")
    func multiChunkProgressionCommitsCompletedChunk() async throws {
        let account = WalletSample.accounts[0]
        let tx1 = makeTransaction(accountID: account.id, index: 1)
        let tx2 = makeTransaction(accountID: account.id, index: 2)
        let chunks = [
            WalletTransactionChunk(inserted: [tx1], newToken: Data()),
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
        #expect(first.inserted == 1)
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
                    WalletTransactionChunk(inserted: [tx1], newToken: Data()),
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

    @Test("Cancellation between accounts stops before the next account")
    func cancellationBetweenAccounts() async throws {
        let card = WalletSample.accounts[0]
        let savings = WalletSample.accounts[1]
        let tx1 = makeTransaction(accountID: card.id, index: 1)
        let tx2 = makeTransaction(accountID: savings.id, index: 2)
        let financeData = FakeFinanceDataSource(
            accounts: [card, savings],
            transactionChunks: [
                card.id: [WalletTransactionChunk(inserted: [tx1], newToken: Data("c1".utf8))],
                savings.id: [WalletTransactionChunk(inserted: [tx2], newToken: Data("s1".utf8))],
            ]
        )
        let inner = FakeBudgetAPI(accounts: [
            makeLinkedBudgetAccount(walletAccount: card, syncVersion: 1),
            makeLinkedBudgetAccount(walletAccount: savings, syncVersion: 1),
        ])
        let taskBox = Mutex<Task<SyncRunResult, Never>?>(nil)
        let api = HookedBudgetAPI(inner: inner) { callIndex in
            // Cancel after card's trailing push (call 2), before savings starts.
            if callIndex == 2 {
                taskBox.withLock { $0?.cancel() }
            }
        }
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let task = Task {
            await engine.run(trigger: .backgroundDelivery)
        }
        taskBox.withLock { $0 = task }

        let result = await task.value
        #expect(result.status == .deferred)
        #expect(result.inserted == 1)
        let cardState = try #require(await inner.syncState(for: card.id))
        #expect(cardState.transactionToken != nil)
        #expect(await inner.syncState(for: savings.id)?.transactionToken == nil)
        #expect(await inner.pushChangesCalls.allSatisfy { $0.request.financeKitAccountID == card.id })
    }

    @Test("Cancellation between chunks leaves server token at last committed chunk")
    func cancellationBetweenChunks() async throws {
        let account = WalletSample.accounts[0]
        let tx1 = makeTransaction(accountID: account.id, index: 1)
        let tx2 = makeTransaction(accountID: account.id, index: 2)
        let token1 = Data("chunk1".utf8)
        let token2 = Data("chunk2".utf8)
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [
                account.id: [
                    WalletTransactionChunk(inserted: [tx1], newToken: token1),
                    WalletTransactionChunk(inserted: [tx2], newToken: token2),
                ]
            ]
        )
        let inner = FakeBudgetAPI(accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 1)])
        let taskBox = Mutex<Task<SyncRunResult, Never>?>(nil)
        let api = HookedBudgetAPI(inner: inner) { callIndex in
            if callIndex == 1 {
                taskBox.withLock { $0?.cancel() }
            }
        }
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let task = Task {
            await engine.run(trigger: .backgroundDelivery)
        }
        taskBox.withLock { $0 = task }

        let result = await task.value
        #expect(result.status == .deferred)
        #expect(result.inserted == 1)
        let firstCallToken = try #require(await inner.pushChangesCalls.first?.request.nextTransactionToken)
        #expect(await inner.syncState(for: account.id)?.transactionToken == firstCallToken)
        #expect(await inner.pushChangesCalls.count == 1)

        let resumed = await engine.run(trigger: .backgroundDelivery)
        #expect(resumed.status == .completed)
        #expect(resumed.inserted == 1)
        #expect(await inner.storedTransactions(for: account.id).count == 2)
    }

    @Test("Cancellation between batches leaves server token unchanged")
    func cancellationBetweenBatches() async throws {
        let account = WalletSample.accounts[0]
        let transactions = (0..<1_200).map { makeTransaction(accountID: account.id, index: $0) }
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [
                account.id: [WalletTransactionChunk(inserted: transactions, newToken: Data("done".utf8))]
            ]
        )
        let inner = FakeBudgetAPI(accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 1)])
        let taskBox = Mutex<Task<SyncRunResult, Never>?>(nil)
        let api = HookedBudgetAPI(inner: inner) { callIndex in
            if callIndex == 1 {
                taskBox.withLock { $0?.cancel() }
            }
        }
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let task = Task {
            await engine.run(trigger: .backgroundDelivery)
        }
        taskBox.withLock { $0 = task }

        let result = await task.value
        #expect(result.status == .deferred)
        #expect(result.inserted == 500)
        #expect(await inner.syncState(for: account.id)?.transactionToken == nil)
        #expect(await inner.pushChangesCalls.count == 1)
    }

    @Test("Cancellation before trailing snapshot push preserves chunk token and skips trailing push")
    func cancellationBeforeTrailingPush() async throws {
        let account = WalletSample.accounts[0]
        let tx = makeTransaction(accountID: account.id, index: 1)
        let token = Data("chunk1".utf8)
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            balances: [account.id: try #require(WalletSample.balances[account.id])],
            transactionChunks: [account.id: [WalletTransactionChunk(inserted: [tx], newToken: token)]]
        )
        let inner = FakeBudgetAPI(accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 1)])
        let taskBox = Mutex<Task<SyncRunResult, Never>?>(nil)
        let api = HookedBudgetAPI(inner: inner) { callIndex in
            if callIndex == 1 {
                taskBox.withLock { $0?.cancel() }
            }
        }
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(settingsStore: settings, financeData: financeData, budgetAPI: api)

        let task = Task {
            await engine.run(trigger: .backgroundDelivery)
        }
        taskBox.withLock { $0 = task }

        let result = await task.value
        #expect(result.status == .deferred)
        let committedToken = try #require(await inner.pushChangesCalls.first?.request.nextTransactionToken)
        #expect(await inner.syncState(for: account.id)?.transactionToken == committedToken)
        #expect(await inner.pushChangesCalls.count == 1)
    }

    @Test("20s run budget stops before next chunk and preserves last committed server token")
    func runBudgetStopsAtCommittedChunkBoundary() async throws {
        let account = WalletSample.accounts[0]
        let tx1 = makeTransaction(accountID: account.id, index: 1)
        let tx2 = makeTransaction(accountID: account.id, index: 2)
        let token1 = Data("chunk1".utf8)
        let token2 = Data("chunk2".utf8)
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [
                account.id: [
                    WalletTransactionChunk(inserted: [tx1], newToken: token1),
                    WalletTransactionChunk(inserted: [tx2], newToken: token2),
                ]
            ]
        )
        let inner = FakeBudgetAPI(accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 1)])
        let clock = Mutex(ContinuousClock.now)
        let api = HookedBudgetAPI(inner: inner) { callIndex in
            if callIndex == 1 {
                clock.withLock { $0 += .seconds(21) }
            }
        }
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let engine = SyncEngine(
            settingsStore: settings,
            financeData: financeData,
            budgetAPI: api,
            runBudget: .seconds(20),
            now: { clock.withLock { $0 } }
        )

        let result = await engine.run(trigger: .backgroundDelivery)
        #expect(result.status == .deferred)
        #expect(result.inserted == 1)
        let firstCallToken = try #require(await inner.pushChangesCalls.first?.request.nextTransactionToken)
        #expect(await inner.syncState(for: account.id)?.transactionToken == firstCallToken)
        #expect(await inner.pushChangesCalls.count == 1)

        let resumed = await engine.run(trigger: .backgroundDelivery)
        #expect(resumed.status == .completed)
        #expect(resumed.inserted == 1)
        #expect(await inner.storedTransactions(for: account.id).count == 2)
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
        let token = Data("chunk1".utf8)
        let financeData = FakeFinanceDataSource(
            accounts: [account],
            transactionChunks: [account.id: [WalletTransactionChunk(inserted: [tx], newToken: token)]]
        )
        let inner = FakeBudgetAPI(accounts: [makeLinkedBudgetAccount(walletAccount: account, syncVersion: 1)])
        let barrier = TwoPartyBarrier()
        let api = BarrierListAccountsBudgetAPI(inner: inner, barrier: barrier)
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
