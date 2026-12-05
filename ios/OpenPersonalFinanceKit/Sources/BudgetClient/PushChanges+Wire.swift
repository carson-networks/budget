import Domain
import Foundation
import SwiftProtobuf

extension Financekit_V1_PushChangesRequest {
    init(domain request: PushChangesRequest) {
        self = .with {
            $0.financekitAccountID = request.financeKitAccountID.uuidString.lowercased()
            $0.upsertedTransactions = request.upserted.map(Financekit_V1_WalletTransaction.init(domain:))
            $0.deletedTransactionIds = request.deletedIDs.map { $0.uuidString.lowercased() }
            if let expectedSyncVersion = request.expectedSyncVersion {
                $0.expectedSyncVersion = expectedSyncVersion
            }
            if let nextTransactionToken = request.nextTransactionToken {
                $0.nextTransactionToken = nextTransactionToken
            }
        }
    }
}

extension PushChangesResult {
    init(wire: Financekit_V1_PushChangesResponse) {
        self.init(
            inserted: Int(wire.inserted),
            updated: Int(wire.updated),
            deleted: Int(wire.deleted),
            unchanged: Int(wire.unchanged),
            syncVersion: wire.syncVersion
        )
    }
}
