import Foundation

public struct PushChangesResult: Equatable, Sendable {
    public let inserted: Int
    public let updated: Int
    public let deleted: Int
    public let unchanged: Int
    public let syncVersion: Int64

    public init(
        inserted: Int = 0,
        updated: Int = 0,
        deleted: Int = 0,
        unchanged: Int = 0,
        syncVersion: Int64
    ) {
        self.inserted = inserted
        self.updated = updated
        self.deleted = deleted
        self.unchanged = unchanged
        self.syncVersion = syncVersion
    }
}
