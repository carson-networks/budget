import Foundation

public struct AccountPauseState: Equatable, Sendable {
    public let financeKitAccountID: UUID
    public let consecutiveInvalidArgumentCount: Int
    public let pausedAt: Date?

    public var isPaused: Bool {
        pausedAt != nil
    }

    public init(
        financeKitAccountID: UUID,
        consecutiveInvalidArgumentCount: Int = 0,
        pausedAt: Date? = nil
    ) {
        self.financeKitAccountID = financeKitAccountID
        self.consecutiveInvalidArgumentCount = consecutiveInvalidArgumentCount
        self.pausedAt = pausedAt
    }
}

public protocol PauseStateStoring: Sendable {
    func state(for financeKitAccountID: UUID, appVersion: String) async throws -> AccountPauseState
    func pausedAccountIDs(appVersion: String) async throws -> Set<UUID>
    @discardableResult
    func recordInvalidArgument(for financeKitAccountID: UUID, appVersion: String, now: Date) async throws
        -> AccountPauseState
    func clear(for financeKitAccountID: UUID, appVersion: String) async throws
}
