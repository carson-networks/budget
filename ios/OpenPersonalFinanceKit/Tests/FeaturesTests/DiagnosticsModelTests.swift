import Domain
import Fakes
import Features
import Foundation
import Testing

struct DiagnosticsModelTests {
    private static func makeModel(
        source: FakeFinanceDataSource = FakeFinanceDataSource.sample(),
        callLog: InMemoryCallLogStore = InMemoryCallLogStore(),
        api: FakeBudgetAPI = FakeBudgetAPI(),
        settingsStore: InMemorySettingsStore = InMemorySettingsStore()
    ) -> DiagnosticsModel {
        DiagnosticsModel(source: source, callLog: callLog, api: api, settingsStore: settingsStore)
    }

    @Test func summarisesEachAccountFromTheSample() async throws {
        let model = Self.makeModel()
        await model.load()

        #expect(model.failure == nil)
        #expect(model.authorization == .authorized)
        #expect(model.accounts.map(\.account.displayName) == ["Apple Card", "Savings"])

        let card = try #require(model.accounts.first)
        #expect(card.account.creditLimit == Decimal(10_000))
        #expect(card.balance?.booked?.amount == Decimal(string: "73.75"))
        #expect(card.balance?.available?.amount == Decimal(string: "9884.15"))
        #expect(card.transactions.count == 5)
        #expect(card.transactions.map(\.transactionDate) == card.transactions.map(\.transactionDate).sorted(by: >))
        #expect(card.statusCounts.map(\.status) == [.authorized, .pending, .booked])
        #expect(card.statusCounts.map(\.count) == [1, 2, 2])

        let range = try #require(card.dateRange)
        #expect(range.lowerBound == card.transactions.last?.transactionDate)
        #expect(range.upperBound == card.transactions.first?.transactionDate)
    }

    @Test func loadsCallLogEntriesNewestFirst() async {
        let first = APICallEntry(
            date: Date(timeIntervalSince1970: 100),
            method: "GetStatus",
            durationMs: 10,
            outcome: .success,
            summary: "0.30.0"
        )
        let second = APICallEntry(
            date: Date(timeIntervalSince1970: 200),
            method: "GetStatus",
            durationMs: 25,
            outcome: .unauthenticated,
            summary: "unauthenticated"
        )
        let model = Self.makeModel(
            source: FakeFinanceDataSource.sample(authorizationStatus: .denied),
            callLog: InMemoryCallLogStore(entries: [first, second])
        )

        await model.load()

        #expect(model.callLogEntries == [second, first])
    }

    @Test func reportsMissingAccess() async {
        let model = Self.makeModel(
            source: FakeFinanceDataSource.sample(authorizationStatus: .denied)
        )
        await model.load()
        #expect(model.authorization == .denied)
        #expect(model.failure == .notAuthorized)
        #expect(model.accounts.isEmpty)
    }

    @Test func reportsLockedData() async {
        let source = FakeFinanceDataSource.sample()
        await source.setInjectedError(.dataUnavailable)
        let model = Self.makeModel(source: source)
        await model.load()
        #expect(model.failure == .dataUnavailable)
    }

    @Test func clearsFailureAfterASuccessfulRetry() async {
        let source = FakeFinanceDataSource.sample()
        let model = Self.makeModel(source: source)

        await source.setInjectedError(.dataUnavailable)
        await model.load()
        #expect(model.failure == .dataUnavailable)

        await source.setInjectedError(nil)
        await model.load()
        #expect(model.failure == nil)
        #expect(model.accounts.count == 2)
    }

    @Test func loadIfNeededLoadsOnce() async {
        let source = FakeFinanceDataSource.sample()
        let model = Self.makeModel(source: source)

        await model.loadIfNeeded()
        #expect(model.accounts.count == 2)

        await source.setInjectedError(.dataUnavailable)
        await model.loadIfNeeded()
        #expect(model.failure == nil)
        #expect(model.accounts.count == 2)

        await model.load()
        #expect(model.failure == .dataUnavailable)
    }

    @Test func loadsServerSyncCursorStateForOwnedAccounts() async throws {
        let source = FakeFinanceDataSource.sample()
        let card = try #require(try await source.accounts().first { $0.kind == .liability })
        let expectedState = AccountSyncState(
            financeKitAccountID: card.id,
            transactionToken: Data([1, 2, 3]),
            syncVersion: 7,
            needsReconcile: true
        )
        let serverAccount = BudgetAccount(
            id: UUID(),
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [card.id],
            ownerKeyName: "My iPhone",
            ownedByCaller: true,
            syncStates: [expectedState]
        )
        let endpoint = try #require(URL(string: "https://budget.example.com/api"))
        let model = Self.makeModel(
            source: source,
            api: FakeBudgetAPI(listAccountsResult: .success([serverAccount])),
            settingsStore: InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret-key"))
        )

        await model.load()

        let cardSummary = try #require(model.accounts.first { $0.id == card.id })
        let savingsSummary = try #require(model.accounts.first { $0.id != card.id })
        #expect(cardSummary.syncState == expectedState)
        #expect(savingsSummary.syncState == nil)
    }
}
