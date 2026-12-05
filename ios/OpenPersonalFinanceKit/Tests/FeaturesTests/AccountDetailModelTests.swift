import Domain
import Fakes
import Features
import Foundation
import Testing

@MainActor
struct AccountDetailModelTests {
    private let endpoint = URL(string: "https://budget.example.com/api")!

    private func makeModel(
        walletAccount: WalletAccount = WalletSample.accounts[0],
        balance: Decimal? = Decimal(string: "412.50"),
        creditLimit: Decimal? = Decimal(string: "10000"),
        lastSyncedAt: Date? = Date(timeIntervalSince1970: 1_775_044_800),
        syncRunner: FakeSyncRunner = FakeSyncRunner(),
        unlinkResult: Result<Void, BudgetAPIError> = .success(())
    ) -> (AccountDetailModel, FakeSyncRunner, FakeBudgetAPI) {
        let budgetAccount = BudgetAccount(
            id: UUID(),
            name: walletAccount.displayName,
            type: walletAccount.budgetAccountType,
            subType: walletAccount.budgetAccountSubType.rawValue,
            balance: balance,
            creditLimit: creditLimit,
            lastSyncedAt: lastSyncedAt,
            financeKitAccountIDs: [walletAccount.id],
            ownerKeyName: "Carson's iPhone",
            ownedByCaller: true
        )
        let api = FakeBudgetAPI(
            unlinkAccountResult: unlinkResult,
            accounts: [budgetAccount]
        )
        let settings = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret"))
        let source = FakeFinanceDataSource(accounts: [walletAccount])
        let model = AccountDetailModel(
            financeKitAccountID: walletAccount.id,
            syncRunner: syncRunner,
            api: api,
            settingsStore: settings,
            source: source
        )
        return (model, syncRunner, api)
    }

    @Test("load populates balance, credit limit, and last sync time")
    func loadPopulatesAccountDetails() async {
        let syncedAt = Date(timeIntervalSince1970: 1_775_044_800)
        let (model, _, _) = makeModel(
            balance: Decimal(string: "412.50"),
            creditLimit: Decimal(string: "10000"),
            lastSyncedAt: syncedAt
        )

        await model.load()

        #expect(model.accountName == "Apple Card")
        #expect(model.balance == Decimal(string: "412.50"))
        #expect(model.creditLimit == Decimal(string: "10000"))
        #expect(model.lastSyncedAt == syncedAt)
        #expect(model.errorMessage == nil)
    }

    @Test("syncNow runs manual sync and reloads account")
    func syncNowRunsManualSync() async {
        let (model, runner, api) = makeModel()

        await model.syncNow()

        #expect(await runner.triggers == [.manual])
        #expect(await api.listAccountsCalls.count == 1)
        #expect(model.errorMessage == nil)
    }

    @Test("fullResync calls resync for the account and reloads")
    func fullResyncCallsResync() async {
        let card = WalletSample.accounts[0]
        let (model, runner, api) = makeModel(walletAccount: card)

        await model.fullResync()

        #expect(await runner.resyncAccountIDs == [card.id])
        #expect(await api.listAccountsCalls.count == 1)
        #expect(model.errorMessage == nil)
    }

    @Test("stopSyncing unlinks account and marks didUnlink")
    func stopSyncingUnlinksAccount() async {
        let card = WalletSample.accounts[0]
        let (model, _, api) = makeModel(walletAccount: card)

        await model.stopSyncing()

        #expect(await api.unlinkAccountCalls.map(\.financeKitAccountID) == [card.id])
        #expect(model.didUnlink)
        #expect(model.errorMessage == nil)
    }

    @Test("stopSyncing surfaces API error without setting didUnlink")
    func stopSyncingSurfacesError() async {
        let (model, _, _) = makeModel(unlinkResult: .failure(.unreachable("offline")))

        await model.stopSyncing()

        #expect(!model.didUnlink)
        #expect(model.errorMessage == "offline")
    }
}
