import Domain
import Foundation
import Testing

struct SyncStalenessTests {
    private let now = Date(timeIntervalSince1970: 1_770_000_000)

    @Test(
        "Computes stale threshold as twice the chosen interval with a 48-hour minimum",
        arguments: [
            (SyncFrequency.hourly, TimeInterval(48 * 60 * 60)),
            (SyncFrequency.daily, TimeInterval(48 * 60 * 60)),
            (SyncFrequency.weekly, TimeInterval(14 * 24 * 60 * 60)),
            (SyncFrequency.off, nil),
        ]
    )
    func computesThreshold(frequency: SyncFrequency, expected: TimeInterval?) {
        #expect(SyncStaleness.threshold(for: frequency) == expected)
    }

    @Test func isStaleOnlyWhenLastSyncedAtExceedsThreshold() {
        let fortyEightHours: TimeInterval = 48 * 60 * 60
        let fourteenDays: TimeInterval = 14 * 24 * 60 * 60

        #expect(
            !SyncStaleness.isStale(
                lastSyncedAt: now.addingTimeInterval(-fortyEightHours),
                frequency: .hourly,
                now: now
            ))
        #expect(
            SyncStaleness.isStale(
                lastSyncedAt: now.addingTimeInterval(-(fortyEightHours + 1)),
                frequency: .hourly,
                now: now
            ))
        #expect(
            SyncStaleness.isStale(
                lastSyncedAt: now.addingTimeInterval(-(fortyEightHours + 1)),
                frequency: .daily,
                now: now
            ))
        #expect(
            !SyncStaleness.isStale(
                lastSyncedAt: now.addingTimeInterval(-fourteenDays),
                frequency: .weekly,
                now: now
            ))
        #expect(
            SyncStaleness.isStale(
                lastSyncedAt: now.addingTimeInterval(-(fourteenDays + 1)),
                frequency: .weekly,
                now: now
            ))
    }

    @Test func neverStaleWhenManualOnlyUnsetOrNeverSynced() {
        let longAgo = now.addingTimeInterval(-30 * 24 * 60 * 60)

        #expect(!SyncStaleness.isStale(lastSyncedAt: longAgo, frequency: .off, now: now))
        #expect(!SyncStaleness.isStale(lastSyncedAt: longAgo, frequency: nil, now: now))
        #expect(!SyncStaleness.isStale(lastSyncedAt: nil, frequency: .hourly, now: now))
    }
}
