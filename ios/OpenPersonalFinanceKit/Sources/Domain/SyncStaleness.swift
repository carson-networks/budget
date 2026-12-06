import Foundation

// Computes when an owned syncing account's server lastSyncedAt is overdue for its chosen schedule.
public enum SyncStaleness {
    public static let minimumThreshold: TimeInterval = 48 * 60 * 60

    public static func threshold(for frequency: SyncFrequency) -> TimeInterval? {
        let interval: TimeInterval
        switch frequency {
        case .hourly: interval = 60 * 60
        case .daily: interval = 24 * 60 * 60
        case .weekly: interval = 7 * 24 * 60 * 60
        case .off: return nil
        }
        return max(interval * 2, minimumThreshold)
    }

    public static func isStale(
        lastSyncedAt: Date?,
        frequency: SyncFrequency?,
        now: Date = .now
    ) -> Bool {
        guard let frequency, let threshold = threshold(for: frequency), let lastSyncedAt else {
            return false
        }
        return now.timeIntervalSince(lastSyncedAt) > threshold
    }
}
