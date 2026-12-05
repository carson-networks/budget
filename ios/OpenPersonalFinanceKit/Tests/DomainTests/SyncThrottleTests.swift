import Domain
import Foundation
import Testing

struct SyncThrottleTests {
    private let base = Date(timeIntervalSince1970: 1_770_000_000)

    @Test("Allows sync when no previous sync exists")
    func nilLastSyncAllowsSync() {
        #expect(SyncThrottle.shouldSync(lastSyncAt: nil, now: base))
    }

    @Test(
        "Throttles within the 5-minute window and allows at or after",
        arguments: [
            (-10.0, false),
            (0.0, false),
            (299.9, false),
            (300.0, true),
            (301.0, true),
        ]
    )
    func respectsFiveMinuteWindow(elapsed: TimeInterval, expected: Bool) {
        let now = base.addingTimeInterval(elapsed)
        #expect(SyncThrottle.shouldSync(lastSyncAt: base, now: now) == expected)
    }

    @Test("Respects custom minimum interval")
    func customInterval() {
        #expect(!SyncThrottle.shouldSync(lastSyncAt: base, now: base.addingTimeInterval(59), minimumInterval: 60))
        #expect(SyncThrottle.shouldSync(lastSyncAt: base, now: base.addingTimeInterval(60), minimumInterval: 60))
    }
}
