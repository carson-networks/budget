import BackgroundTasks
import Domain
import os

// Schedules and handles BGAppRefreshTask wakes using the saved SyncFrequency.
nonisolated enum BackgroundRefresh {
    static let identifier = "net.carsonnetworks.OpenPersonalFinance.refresh"

    private static let logger = Logger(subsystem: "net.carsonnetworks.OpenPersonalFinance", category: "App")

    static func schedule(store: any ScheduleStoring) async {
        let frequency: SyncFrequency?
        do {
            frequency = try await store.frequency()
        } catch {
            logger.error("Reading sync frequency failed: \(String(describing: error), privacy: .public)")
            return
        }
        await schedule(frequency: frequency)
    }

    static func schedule(frequency: SyncFrequency?) async {
        guard let earliestBeginDate = BackgroundRefreshSchedule.earliestBeginDate(for: frequency) else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = earliestBeginDate
        do {
            try await BGTaskScheduler.shared.submitTaskRequest(request)
        } catch {
            logger.error("Scheduling background refresh failed: \(String(describing: error), privacy: .public)")
        }
    }

    static func handle(store: any ScheduleStoring, runSync: () async -> Void) async {
        // Scheduled first, so the next refresh is requested even if this one runs out of time.
        await schedule(store: store)
        await runSync()
    }
}
