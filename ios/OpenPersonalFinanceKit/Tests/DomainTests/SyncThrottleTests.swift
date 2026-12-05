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
        "Throttles within the 10-second window and allows at or after",
        arguments: [
            (-1.0, false),
            (0.0, false),
            (9.9, false),
            (10.0, true),
            (11.0, true),
        ]
    )
    func respectsTenSecondWindow(elapsed: TimeInterval, expected: Bool) {
        let now = base.addingTimeInterval(elapsed)
        #expect(SyncThrottle.shouldSync(lastSyncAt: base, now: now) == expected)
    }

    @Test("Respects custom minimum interval")
    func customInterval() {
        #expect(!SyncThrottle.shouldSync(lastSyncAt: base, now: base.addingTimeInterval(59), minimumInterval: 60))
        #expect(SyncThrottle.shouldSync(lastSyncAt: base, now: base.addingTimeInterval(60), minimumInterval: 60))
    }
}
