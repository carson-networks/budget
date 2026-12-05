import Foundation

public struct WalletTransactionChunk: Sendable {
    public let inserted: [WalletTransaction]
    public let updated: [WalletTransaction]
    public let deleted: [UUID]
    public let newToken: Data

    package init(
        inserted: [WalletTransaction] = [],
        updated: [WalletTransaction] = [],
        deleted: [UUID] = [],
        newToken: Data
    ) {
        self.inserted = inserted
        self.updated = updated
        self.deleted = deleted
        self.newToken = newToken
    }
}
