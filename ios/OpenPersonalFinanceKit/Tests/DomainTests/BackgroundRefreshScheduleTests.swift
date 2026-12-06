import Domain
import Foundation
import Testing

struct BackgroundRefreshScheduleTests {
    private let base = Date(timeIntervalSince1970: 1_770_000_000)

    @Test(
        "Maps each frequency to its background refresh interval",
        arguments: [
            (SyncFrequency.hourly, TimeInterval(60 * 60)),
            (SyncFrequency.daily, TimeInterval(6 * 60 * 60)),
            (SyncFrequency.weekly, TimeInterval(24 * 60 * 60)),
            (SyncFrequency.off, nil),
        ]
    )
    func mapsFrequencyToInterval(frequency: SyncFrequency, expected: TimeInterval?) {
        #expect(BackgroundRefreshSchedule.interval(for: frequency) == expected)
    }

    @Test(
        "Computes earliestBeginDate from saved frequency and disables scheduling when off or unset",
        arguments: [
            (SyncFrequency?.some(.hourly), Date(timeIntervalSince1970: 1_770_000_000 + 60 * 60)),
            (SyncFrequency?.some(.daily), Date(timeIntervalSince1970: 1_770_000_000 + 6 * 60 * 60)),
            (SyncFrequency?.some(.weekly), Date(timeIntervalSince1970: 1_770_000_000 + 24 * 60 * 60)),
            (SyncFrequency?.some(.off), nil),
            (SyncFrequency?.none, nil),
        ]
    )
    func computesEarliestBeginDate(frequency: SyncFrequency?, expected: Date?) {
        #expect(BackgroundRefreshSchedule.earliestBeginDate(for: frequency, from: base) == expected)
    }
}
