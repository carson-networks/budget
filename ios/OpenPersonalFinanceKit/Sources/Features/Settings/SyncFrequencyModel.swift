import Domain
import Observation
import os

@Observable
public final class SyncFrequencyModel {
    public private(set) var frequency: SyncFrequency = .off
    public private(set) var backgroundRefreshStatus: BackgroundRefreshStatus = .available
    public private(set) var isSaving = false
    public private(set) var failed = false
    private let store: any ScheduleStoring
    private let delivery: any BackgroundDeliveryControl
    private let checkBackgroundRefreshStatus: () -> BackgroundRefreshStatus
    private let onFrequencyApplied: @Sendable (SyncFrequency) async -> Void

    public var showsBackgroundRefreshWarning: Bool {
        frequency != .off && backgroundRefreshStatus != .available
    }

    public init(
        store: any ScheduleStoring,
        delivery: any BackgroundDeliveryControl,
        backgroundRefreshStatus: @escaping () -> BackgroundRefreshStatus = { .available },
        onFrequencyApplied: @escaping @Sendable (SyncFrequency) async -> Void = { _ in }
    ) {
        self.store = store
        self.delivery = delivery
        self.checkBackgroundRefreshStatus = backgroundRefreshStatus
        self.onFrequencyApplied = onFrequencyApplied
    }

    public func refreshBackgroundRefreshStatus() {
        backgroundRefreshStatus = checkBackgroundRefreshStatus()
    }

    // Called at launch: applies the saved choice again, then shows it.
    public func applySavedFrequency() async {
        do {
            let saved = try await store.frequency()
            if let saved {
                await delivery.apply(saved)
            }
            let effective = saved ?? .off
            frequency = effective
            refreshBackgroundRefreshStatus()
            await onFrequencyApplied(effective)
            failed = false
        } catch {
            Log.logger.error("Applying the saved frequency failed: \(String(describing: error), privacy: .public)")
            failed = true
        }
    }

    // Shows the choice at once and puts the old one back if it can't be applied and saved.
    public func select(_ newValue: SyncFrequency) async {
        // A second pick while saving could finish first and leave the screen out of step with what was saved.
        guard !isSaving, newValue != frequency else { return }
        isSaving = true
        defer { isSaving = false }
        let previous = frequency
        frequency = newValue
        do {
            await delivery.apply(newValue)
            try await store.save(newValue)
            await onFrequencyApplied(newValue)
            refreshBackgroundRefreshStatus()
            Log.logger.info("Background delivery set to \(newValue.rawValue, privacy: .public)")
            failed = false
        } catch {
            Log.logger.error("Setting the frequency failed: \(String(describing: error), privacy: .public)")
            frequency = previous
            failed = true
        }
    }
}
