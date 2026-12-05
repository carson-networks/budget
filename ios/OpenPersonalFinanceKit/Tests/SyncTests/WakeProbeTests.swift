import Domain
import Fakes
import Foundation
import Sync
import Testing

struct WakeProbeTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private let source = FakeFinanceDataSource.sample()
    private let log = InMemoryLogStore<WakeLogEntry>()
    private let probe: WakeProbe

    init() {
        probe = WakeProbe(source: source, log: log, now: { Self.now })
    }

    @Test func logsAccountCountWhenReadable() async {
        await probe.run(trigger: .backgroundDelivery, dataTypes: [.transactions, .balances])

        let expected = WakeLogEntry(
            date: Self.now,
            trigger: .backgroundDelivery,
            dataTypes: [.transactions, .balances],
            outcome: .succeeded,
            accountCount: 2,
            changeCount: 0
        )
        #expect(await log.entries() == [expected])
    }

    @Test(arguments: [
        (FinanceDataError.dataUnavailable, WakeLogEntry.Outcome.dataUnavailable),
        (.notAuthorized, .notAuthorized),
    ])
    func logsAFailedRead(error: FinanceDataError, expected: WakeLogEntry.Outcome) async {
        await source.setInjectedError(error)

        await probe.run(trigger: .backgroundDelivery, dataTypes: [.accounts])

        let entry = await log.entries().first
        #expect(entry?.outcome == expected)
        #expect(entry?.accountCount == 0)
    }

    @Test func aCancelledWakeStillWritesItsLine() async {
        let log = CancellationRefusingLog()
        let probe = WakeProbe(source: source, log: log, now: { Self.now })

        let wake = Task {
            while !Task.isCancelled {
                await Task.yield()
            }
            await probe.run(trigger: .backgroundDelivery, dataTypes: [.transactions])
        }
        wake.cancel()
        await wake.value

        let entry = await log.entries().first
        #expect(entry?.outcome == .cancelled)
        #expect(entry?.accountCount == 0)
    }
}

// Refuses writes from a cancelled task, as a write that sleeps on lock contention would.
private actor CancellationRefusingLog: LogStoring {
    private var stored: [WakeLogEntry] = []

    func append(_ entry: WakeLogEntry) throws {
        try Task.checkCancellation()
        stored.append(entry)
    }

    func entries() -> [WakeLogEntry] {
        stored
    }
}
