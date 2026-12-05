import Foundation

public enum SyncThrottle {
    public static let defaultMinimumInterval: TimeInterval = 5 * 60

    public static func shouldSync(
        lastSyncAt: Date?,
        now: Date,
        minimumInterval: TimeInterval = defaultMinimumInterval
    ) -> Bool {
        guard let lastSyncAt else { return true }
        return now.timeIntervalSince(lastSyncAt) >= minimumInterval
    }
}
