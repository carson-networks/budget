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
            if let balanceSnapshot = request.balanceSnapshot {
                $0.balanceSnapshot = Financekit_V1_AccountBalanceSnapshot(domain: balanceSnapshot)
            }
            if let creditLimit = request.creditLimit {
                $0.creditLimit = WireFormatting.unsignedDecimalString(creditLimit)
            }
            if let reconcileIDs = request.reconcileTransactionIDs {
                $0.reconcile = .with {
                    $0.presentTransactionIds = reconcileIDs.map { $0.uuidString.lowercased() }
                }
            }
        }
    }
}

extension Financekit_V1_AccountBalanceSnapshot {
    init(domain balance: WalletBalance) {
        self = .with {
            if let available = balance.available {
                $0.available = Financekit_V1_BalanceEntry(domain: available)
            }
            if let booked = balance.booked {
                $0.booked = Financekit_V1_BalanceEntry(domain: booked)
            }
        }
    }
}

extension Financekit_V1_BalanceEntry {
    init(domain entry: WalletBalance.Entry) {
        self = .with {
            $0.amount = WireFormatting.unsignedDecimalString(entry.amount)
            $0.isCredit = entry.creditDebitIndicator == .credit
            $0.asOf = Google_Protobuf_Timestamp(date: entry.asOfDate)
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
