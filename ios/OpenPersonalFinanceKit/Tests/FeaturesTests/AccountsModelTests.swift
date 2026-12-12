import Domain
import Fakes
import Features
import Foundation
import Testing

struct AccountsModelTests {
    private static let endpoint = URL(string: "https://budget.example.com/api")!

    private static func makeSettingsStore() -> InMemorySettingsStore {
        InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret-key"))
    }

    @Test func joinsWalletAndServerAccountsIntoFourStates() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let savings = try #require(walletAccounts.first { $0.kind == .asset })
        let removedID = UUID()

        let serverAccounts = [
            BudgetAccount(
                id: UUID(),
                name: "Apple Card",
                type: .creditCards,
                subType: "apple_card",
                financeKitAccountIDs: [card.id],
                ownerKeyName: "My iPhone",
                ownedByCaller: true
            ),
            BudgetAccount(
                id: UUID(),
                name: "Joint Savings",
                type: .cash,
                subType: "apple_savings",
                financeKitAccountIDs: [savings.id],
                ownerKeyName: "Partner's iPhone",
                ownedByCaller: false
            ),
            BudgetAccount(
                id: UUID(),
                name: "Old Account",
                type: .cash,
                subType: "apple_cash",
                financeKitAccountIDs: [removedID],
                ownerKeyName: "My iPhone",
                ownedByCaller: true
            ),
        ]
        let api = FakeBudgetAPI(listAccountsResult: .success(serverAccounts))
        let model = AccountsModel(
            source: source,
            api: api,
            settingsStore: Self.makeSettingsStore(),
            scheduleStore: InMemoryScheduleStore()
        )

        await model.load()

        #expect(model.failure == nil)
        #expect(model.rows.count == 3)
        if case .syncing(let w, let b) = model.rows[0].state {
            #expect(w.id == card.id)
            #expect(b.name == "Apple Card")
        } else {
            Issue.record("Expected syncing state for Apple Card")
        }
        if case .syncedByOther(let w, _, let owner) = model.rows[1].state {
            #expect(w.id == savings.id)
            #expect(owner == "Partner's iPhone")
        } else {
            Issue.record("Expected syncedByOther state for Savings")
        }
        if case .removedFromWallet(let b) = model.rows[2].state {
            #expect(b.name == "Old Account")
        } else {
            Issue.record("Expected removedFromWallet state")
        }
    }

    @Test func addNewAccountUsesDisplayNameWhenBlankAndCustomNameWhenProvided() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let savings = try #require(walletAccounts.first { $0.kind == .asset })
        let api = FakeBudgetAPI()
        let model = AccountsModel(
            source: source,
            api: api,
            settingsStore: Self.makeSettingsStore(),
            scheduleStore: InMemoryScheduleStore()
        )
        await model.load()

        let ok1 = await model.addNewAccount(walletAccount: card, customName: "   ")
        let ok2 = await model.addNewAccount(walletAccount: savings, customName: "Emergency Fund")

        #expect(ok1)
        #expect(ok2)
        let calls = await api.linkAccountCalls
        #expect(calls.count == 2)
        #expect(
            calls[0].link
                == AccountLink(
                    financeKitAccountID: card.id,
                    target: .newAccount(
                        AccountLink.NewAccount(
                            name: "Apple Card",
                            type: .creditCards,
                            subType: .appleCard,
                            currencyCode: "USD",
                            institutionName: card.institutionName
                        )
                    ),
                    takeOver: false
                ))
        #expect(
            calls[1].link
                == AccountLink(
                    financeKitAccountID: savings.id,
                    target: .newAccount(
                        AccountLink.NewAccount(
                            name: "Emergency Fund",
                            type: .cash,
                            subType: .appleSavings,
                            currencyCode: "USD",
                            institutionName: savings.institutionName
                        )
                    ),
                    takeOver: false
                ))
    }

    @Test func linkToExistingAndTakeOverSendTakeOverFlag() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let existingID = UUID()
        let existingBudget = BudgetAccount(
            id: existingID,
            name: "Shared Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [UUID()],
            ownerKeyName: "Other Phone",
            ownedByCaller: false
        )
        let api = FakeBudgetAPI(listAccountsResult: .success([existingBudget]))
        let model = AccountsModel(
            source: source,
            api: api,
            settingsStore: Self.makeSettingsStore(),
            scheduleStore: InMemoryScheduleStore()
        )
        await model.load()

        #expect(model.linkCandidates(for: card) == [existingBudget])

        let linked = await model.linkToExistingAccount(walletAccount: card, existingAccountID: existingID)
        #expect(linked)
        await model.takeOver(walletAccount: card, budgetAccount: existingBudget)

        let calls = await api.linkAccountCalls
        #expect(calls.count == 2)
        #expect(
            calls[0].link
                == AccountLink(financeKitAccountID: card.id, target: .existingAccount(existingID), takeOver: true))
        #expect(
            calls[1].link
                == AccountLink(financeKitAccountID: card.id, target: .existingAccount(existingID), takeOver: true))
    }

    @Test func unlinkCallsUnlinkAccountAndHandlesErrors() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let api = FakeBudgetAPI()
        let model = AccountsModel(
            source: source,
            api: api,
            settingsStore: Self.makeSettingsStore(),
            scheduleStore: InMemoryScheduleStore()
        )
        await model.load()

        await model.unlink(financeKitAccountID: card.id)
        let unlinks = await api.unlinkAccountCalls
        #expect(unlinks.count == 1)
        #expect(unlinks[0].financeKitAccountID == card.id)
        #expect(model.actionError == nil)

        await api.setUnlinkAccountResult(.failure(.notFound))
        await model.unlink(financeKitAccountID: card.id)
        #expect(model.actionError != nil)
        model.dismissActionError()
        #expect(model.actionError == nil)
    }

    @Test func reportsUnauthenticatedAndUnreachableFailures() async {
        let source = FakeFinanceDataSource.sample()
        let api = FakeBudgetAPI(listAccountsResult: .failure(.unauthenticated))
        let model = AccountsModel(
            source: source,
            api: api,
            settingsStore: Self.makeSettingsStore(),
            scheduleStore: InMemoryScheduleStore()
        )

        await model.load()
        #expect(model.failure == .unauthenticated)

        await api.setListAccountsResult(.failure(.unreachable("offline")))
        await model.load()
        #expect(model.failure == .unreachable("offline"))
    }

    @Test func staleSyncBannerAppearsOnlyForStaleOwnedSyncingAccountsAndHidesForManualOnly() async throws {
        let now = Date(timeIntervalSince1970: 1_770_000_000)
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let savings = try #require(walletAccounts.first { $0.kind == .asset })

        let serverAccounts = [
            BudgetAccount(
                id: UUID(),
                name: "Apple Card",
                type: .creditCards,
                subType: "apple_card",
                lastSyncedAt: now.addingTimeInterval(-49 * 60 * 60),
                financeKitAccountIDs: [card.id],
                ownerKeyName: "My iPhone",
                ownedByCaller: true
            ),
            // Owned by another key: stale timestamp must not trigger this phone's banner.
            BudgetAccount(
                id: UUID(),
                name: "Joint Savings",
                type: .cash,
                subType: "apple_savings",
                lastSyncedAt: now.addingTimeInterval(-200 * 60 * 60),
                financeKitAccountIDs: [savings.id],
                ownerKeyName: "Partner's iPhone",
                ownedByCaller: false
            ),
            // Removed from Wallet: not an active syncing account.
            BudgetAccount(
                id: UUID(),
                name: "Old Account",
                type: .cash,
                subType: "apple_cash",
                lastSyncedAt: now.addingTimeInterval(-200 * 60 * 60),
                financeKitAccountIDs: [UUID()],
                ownerKeyName: "My iPhone",
                ownedByCaller: true
            ),
        ]
        let scheduleStore = InMemoryScheduleStore(frequency: .hourly)
        let api = FakeBudgetAPI(listAccountsResult: .success(serverAccounts))
        let model = AccountsModel(
            source: source,
            api: api,
            settingsStore: Self.makeSettingsStore(),
            scheduleStore: scheduleStore,
            now: { now }
        )

        await model.load()
        #expect(model.showsStaleSyncBanner)

        // Weekly has a 14-day threshold, so 49 hours is not stale.
        try await scheduleStore.save(.weekly)
        await model.loadIfNeeded()
        #expect(!model.showsStaleSyncBanner)

        // Daily has a 48-hour threshold, so 49 hours is stale.
        try await scheduleStore.save(.daily)
        await model.loadIfNeeded()
        #expect(model.showsStaleSyncBanner)

        // Manual Only hides the stale-sync banner.
        try await scheduleStore.save(.off)
        await model.loadIfNeeded()
        #expect(!model.showsStaleSyncBanner)
    }

    @Test func staleSyncBannerIgnoresAccountsOwnedByOtherDevices() async throws {
        let now = Date(timeIntervalSince1970: 1_770_000_000)
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let savings = try #require(walletAccounts.first { $0.kind == .asset })

        let serverAccounts = [
            BudgetAccount(
                id: UUID(),
                name: "Apple Card",
                type: .creditCards,
                subType: "apple_card",
                lastSyncedAt: now.addingTimeInterval(-60 * 60),
                financeKitAccountIDs: [card.id],
                ownerKeyName: "My iPhone",
                ownedByCaller: true
            ),
            BudgetAccount(
                id: UUID(),
                name: "Joint Savings",
                type: .cash,
                subType: "apple_savings",
                lastSyncedAt: now.addingTimeInterval(-200 * 60 * 60),
                financeKitAccountIDs: [savings.id],
                ownerKeyName: "Partner's iPhone",
                ownedByCaller: false
            ),
        ]
        let scheduleStore = InMemoryScheduleStore(frequency: .hourly)
        let api = FakeBudgetAPI(listAccountsResult: .success(serverAccounts))
        let model = AccountsModel(
            source: source,
            api: api,
            settingsStore: Self.makeSettingsStore(),
            scheduleStore: scheduleStore,
            now: { now }
        )

        await model.load()
        #expect(!model.showsStaleSyncBanner)
    }

    @Test func everyLinkSyncsOnlyTheLinkedAccountThroughSyncStatus() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let savings = try #require(walletAccounts.first { $0.kind == .asset })
        let existingBudget = BudgetAccount(
            id: UUID(),
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [UUID()],
            ownerKeyName: "Old Phone",
            ownedByCaller: false
        )
        let api = FakeBudgetAPI(listAccountsResult: .success([existingBudget]))
        let runner = FakeSyncRunner(results: [
            SyncRunResult(status: .completed),
            SyncRunResult(status: .completed),
            SyncRunResult(status: .deferred),
        ])
        let syncStatus = SyncStatusModel(runner: runner, callLog: InMemoryCallLogStore())
        let model = AccountsModel(
            source: source,
            api: api,
            settingsStore: Self.makeSettingsStore(),
            scheduleStore: InMemoryScheduleStore(),
            syncStatus: syncStatus
        )

        #expect(await model.addNewAccount(walletAccount: savings, customName: ""))
        await model.postLinkSync?.value
        #expect(await model.linkToExistingAccount(walletAccount: card, existingAccountID: existingBudget.id))
        await model.postLinkSync?.value
        await model.takeOver(walletAccount: card, budgetAccount: existingBudget)
        await model.postLinkSync?.value

        #expect(await runner.syncedAccountIDs == [savings.id, card.id, card.id])
        #expect(await runner.triggers.isEmpty)
        #expect(!syncStatus.isSyncing)
        #expect(
            syncStatus.accountStatus(financeKitAccountID: card.id, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "Will Retry", tone: .warning))
    }

    @Test(.timeLimit(.minutes(1)))
    func takeOverReturnsWithTheRowUpdatedBeforeItsSyncFinishes() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let otherOwned = BudgetAccount(
            id: UUID(),
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [UUID()],
            ownerKeyName: "Old Phone",
            ownedByCaller: false
        )
        let api = FakeBudgetAPI(listAccountsResult: .success([otherOwned]))
        let runner = FakeSyncRunner(delay: .seconds(3600))
        let syncStatus = SyncStatusModel(runner: runner, callLog: InMemoryCallLogStore())
        let model = AccountsModel(
            source: source,
            api: api,
            settingsStore: Self.makeSettingsStore(),
            scheduleStore: InMemoryScheduleStore(),
            syncStatus: syncStatus
        )
        await model.load()
        await api.setListAccountsResult(
            .success([
                BudgetAccount(
                    id: otherOwned.id,
                    name: "Apple Card",
                    type: .creditCards,
                    subType: "apple_card",
                    financeKitAccountIDs: [card.id],
                    ownerKeyName: "My iPhone",
                    ownedByCaller: true
                )
            ]))

        await model.takeOver(walletAccount: card, budgetAccount: otherOwned)

        #expect(!model.isMutating)
        let cardRow = try #require(model.rows.first { $0.id == "wallet-\(card.id.uuidString)" })
        guard case .syncing = cardRow.state else {
            Issue.record("Expected the taken-over row to be syncing, got \(cardRow.state)")
            return
        }
        let sync = try #require(model.postLinkSync)
        while await runner.syncedAccountIDs.isEmpty {
            await Task.yield()
        }
        #expect(syncStatus.isSyncing)
        #expect(
            syncStatus.accountStatus(financeKitAccountID: card.id, lastSyncedAt: nil)
                == SyncStatusModel.AccountSyncStatus(text: "Syncing…", tone: .neutral))

        sync.cancel()
        await sync.value
        #expect(!syncStatus.isSyncing)
    }

    @Test func loadsPausedAccountIDsFromPauseStateStore() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let pauseStore = InMemoryPauseStateStore()
        for _ in 0..<3 {
            _ = try await pauseStore.recordInvalidArgument(
                for: card.id,
                appVersion: "1.0 (1)",
                now: Date(timeIntervalSince1970: 1_770_000_000)
            )
        }
        let api = FakeBudgetAPI(listAccountsResult: .success([]))
        let model = AccountsModel(
            source: source,
            api: api,
            settingsStore: Self.makeSettingsStore(),
            scheduleStore: InMemoryScheduleStore(),
            pauseStateStore: pauseStore,
            appVersion: "1.0 (1)"
        )

        await model.load()
        #expect(model.pausedAccountIDs == [card.id])
    }
}
