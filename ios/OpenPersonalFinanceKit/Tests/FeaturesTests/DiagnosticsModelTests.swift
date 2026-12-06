import Domain
import Fakes
import Features
import Foundation
import Testing

struct DiagnosticsModelTests {
    private static func makeModel(
        source: FakeFinanceDataSource = FakeFinanceDataSource.sample(),
        callLog: InMemoryCallLogStore = InMemoryCallLogStore()
    ) -> DiagnosticsModel {
        DiagnosticsModel(source: source, callLog: callLog)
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
    }

    @Test func loadIfNeededLoadsOnce() async {
        let source = FakeFinanceDataSource.sample()
        let model = Self.makeModel(source: source)

        await model.loadIfNeeded()
        #expect(model.authorization == .authorized)

        await source.setInjectedError(.dataUnavailable)
        await model.loadIfNeeded()
        #expect(model.failure == nil)

        await model.load()
        #expect(model.failure == .dataUnavailable)
    }
}
