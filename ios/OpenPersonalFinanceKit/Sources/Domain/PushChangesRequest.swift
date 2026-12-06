import Foundation

public struct PushChangesRequest: Sendable {
    public let financeKitAccountID: UUID
    public let upserted: [WalletTransaction]
    public let deletedIDs: [UUID]
    public let expectedSyncVersion: Int64?
    public let nextTransactionToken: Data?
    public let balanceSnapshot: WalletBalance?
    public let creditLimit: Decimal?
    public let reconcileTransactionIDs: [UUID]?

    public init(
        financeKitAccountID: UUID,
        upserted: [WalletTransaction] = [],
        deletedIDs: [UUID] = [],
        expectedSyncVersion: Int64? = nil,
        nextTransactionToken: Data? = nil,
        balanceSnapshot: WalletBalance? = nil,
        creditLimit: Decimal? = nil,
        reconcileTransactionIDs: [UUID]? = nil
    ) {
        self.financeKitAccountID = financeKitAccountID
        self.upserted = upserted
        self.deletedIDs = deletedIDs
        self.expectedSyncVersion = expectedSyncVersion
        self.nextTransactionToken = nextTransactionToken
        self.balanceSnapshot = balanceSnapshot
        self.creditLimit = creditLimit
        self.reconcileTransactionIDs = reconcileTransactionIDs
    }
}
