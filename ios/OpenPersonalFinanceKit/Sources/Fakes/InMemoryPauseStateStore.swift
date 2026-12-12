import Domain
import Foundation

public actor InMemoryPauseStateStore: PauseStateStoring {
    public static let pauseThreshold = 3

    private var appVersion: String?
    private var states: [UUID: AccountPauseState] = [:]

    public init() {}

    public func state(for financeKitAccountID: UUID, appVersion: String) async throws -> AccountPauseState {
        resetIfVersionChanged(appVersion)
        return states[financeKitAccountID] ?? AccountPauseState(financeKitAccountID: financeKitAccountID)
    }

    public func pausedAccountIDs(appVersion: String) async throws -> Set<UUID> {
        resetIfVersionChanged(appVersion)
        return Set(states.values.filter(\.isPaused).map(\.financeKitAccountID))
    }

    public func recordInvalidArgument(
        for financeKitAccountID: UUID,
        appVersion: String,
        now: Date
    ) async throws -> AccountPauseState {
        resetIfVersionChanged(appVersion)
        let previous = states[financeKitAccountID]
        let nextCount = (previous?.consecutiveInvalidArgumentCount ?? 0) + 1
        let pausedAt = previous?.pausedAt ?? (nextCount >= Self.pauseThreshold ? now : nil)
        let updated = AccountPauseState(
            financeKitAccountID: financeKitAccountID,
            consecutiveInvalidArgumentCount: nextCount,
            pausedAt: pausedAt
        )
        states[financeKitAccountID] = updated
        return updated
    }

    public func clear(for financeKitAccountID: UUID, appVersion: String) async throws {
        resetIfVersionChanged(appVersion)
        states.removeValue(forKey: financeKitAccountID)
    }

    private func resetIfVersionChanged(_ version: String) {
        if appVersion != version {
            appVersion = version
            states.removeAll()
        }
    }
}
