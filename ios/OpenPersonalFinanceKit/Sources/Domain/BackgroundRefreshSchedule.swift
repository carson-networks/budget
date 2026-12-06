import Foundation

// Derives BGAppRefreshTask reschedule intervals from the saved sync frequency.
public enum BackgroundRefreshSchedule {
    public static func interval(for frequency: SyncFrequency) -> TimeInterval? {
        switch frequency {
        case .hourly: 60 * 60
        case .daily: 6 * 60 * 60
        case .weekly: 24 * 60 * 60
        case .off: nil
        }
    }

    public static func earliestBeginDate(for frequency: SyncFrequency?, from now: Date = .now) -> Date? {
        guard let frequency, let interval = interval(for: frequency) else { return nil }
        return now.addingTimeInterval(interval)
    }
}
