import Foundation

public struct AccountSyncState: Equatable, Sendable {
    public let financeKitAccountID: UUID
    public let transactionToken: Data?
    public let syncVersion: Int64
    public let needsReconcile: Bool

    public init(
        financeKitAccountID: UUID,
        transactionToken: Data? = nil,
        syncVersion: Int64 = 0,
        needsReconcile: Bool = false
    ) {
        self.financeKitAccountID = financeKitAccountID
        self.transactionToken = transactionToken
        self.syncVersion = syncVersion
        self.needsReconcile = needsReconcile
    }
}
