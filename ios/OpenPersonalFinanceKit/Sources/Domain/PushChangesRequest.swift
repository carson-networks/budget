import Foundation

public struct PushChangesRequest: Sendable {
    public let financeKitAccountID: UUID
    public let upserted: [WalletTransaction]
    public let deletedIDs: [UUID]
    public let expectedSyncVersion: Int64?
    public let nextTransactionToken: Data?

    public init(
        financeKitAccountID: UUID,
        upserted: [WalletTransaction] = [],
        deletedIDs: [UUID] = [],
        expectedSyncVersion: Int64? = nil,
        nextTransactionToken: Data? = nil
    ) {
        self.financeKitAccountID = financeKitAccountID
        self.upserted = upserted
        self.deletedIDs = deletedIDs
        self.expectedSyncVersion = expectedSyncVersion
        self.nextTransactionToken = nextTransactionToken
    }
}
