import Foundation

public struct SyncRunResult: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case completed
        case notConfigured
        case unauthenticated
        case notAuthorized
        case deferred
    }

    public struct AccountCounts: Equatable, Sendable {
        public let inserted: Int
        public let updated: Int
        public let deleted: Int
        public let unchanged: Int

        public init(inserted: Int = 0, updated: Int = 0, deleted: Int = 0, unchanged: Int = 0) {
            self.inserted = inserted
            self.updated = updated
            self.deleted = deleted
            self.unchanged = unchanged
        }

        public var isEmpty: Bool {
            inserted == 0 && updated == 0 && deleted == 0 && unchanged == 0
        }
    }

    public let status: Status
    public let inserted: Int
    public let updated: Int
    public let deleted: Int
    public let unchanged: Int
    public let accountCounts: [UUID: AccountCounts]

    public init(
        status: Status,
        inserted: Int = 0,
        updated: Int = 0,
        deleted: Int = 0,
        unchanged: Int = 0,
        accountCounts: [UUID: AccountCounts] = [:]
    ) {
        self.status = status
        self.inserted = inserted
        self.updated = updated
        self.deleted = deleted
        self.unchanged = unchanged
        self.accountCounts = accountCounts
    }
}
