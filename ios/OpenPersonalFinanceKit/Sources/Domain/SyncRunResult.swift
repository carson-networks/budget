import Foundation

public struct SyncRunResult: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case completed
        case notConfigured
        case unauthenticated
        case notAuthorized
        case deferred
    }

    public let status: Status
    public let inserted: Int
    public let updated: Int
    public let deleted: Int
    public let unchanged: Int

    public init(
        status: Status,
        inserted: Int = 0,
        updated: Int = 0,
        deleted: Int = 0,
        unchanged: Int = 0
    ) {
        self.status = status
        self.inserted = inserted
        self.updated = updated
        self.deleted = deleted
        self.unchanged = unchanged
    }
}
