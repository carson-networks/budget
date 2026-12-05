import Domain
import Fakes
import Features
import Foundation
import Testing

struct DiagnosticsModelTests {
    @Test func summarisesEachAccountFromTheSample() async throws {
        let model = DiagnosticsModel(
            source: FakeFinanceDataSource.sample(),
            callLog: InMemoryCallLogStore()
        )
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
        let model = DiagnosticsModel(
            source: FakeFinanceDataSource.sample(authorizationStatus: .denied),
            callLog: InMemoryCallLogStore(entries: [first, second])
        )

        await model.load()

        #expect(model.callLogEntries == [second, first])
    }

    @Test func reportsMissingAccess() async {
        let model = DiagnosticsModel(
            source: FakeFinanceDataSource.sample(authorizationStatus: .denied),
            callLog: InMemoryCallLogStore()
        )
        await model.load()
        #expect(model.authorization == .denied)
        #expect(model.failure == .notAuthorized)
        #expect(model.accounts.isEmpty)
    }

    @Test func reportsLockedData() async {
        let source = FakeFinanceDataSource.sample()
        await source.setInjectedError(.dataUnavailable)
        let model = DiagnosticsModel(source: source, callLog: InMemoryCallLogStore())
        await model.load()
        #expect(model.failure == .dataUnavailable)
    }

    @Test func clearsFailureAfterASuccessfulRetry() async {
        let source = FakeFinanceDataSource.sample()
        let model = DiagnosticsModel(source: source, callLog: InMemoryCallLogStore())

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
        let model = DiagnosticsModel(source: source, callLog: InMemoryCallLogStore())

        await model.loadIfNeeded()
        #expect(model.accounts.count == 2)

        await source.setInjectedError(.dataUnavailable)
        await model.loadIfNeeded()
        #expect(model.failure == nil)
        #expect(model.accounts.count == 2)

        await model.load()
        #expect(model.failure == .dataUnavailable)
    }
}
