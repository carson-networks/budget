import Domain
import Foundation
import SwiftProtobuf

extension Financekit_V1_WalletTransaction {
    init(domain transaction: WalletTransaction) {
        self = .with {
            $0.id = transaction.id.uuidString.lowercased()
            $0.amount = Self.unsignedDecimalString(transaction.amount)
            $0.isCredit = transaction.creditDebitIndicator == .credit
            $0.description_p = transaction.transactionDescription
            if let merchantName = transaction.merchantName {
                $0.merchantName = merchantName
            }
            if let mcc = transaction.merchantCategoryCode, let int32 = Int32(exactly: mcc) {
                $0.merchantCategoryCode = int32
            }
            $0.transactionDate = Google_Protobuf_Timestamp(date: transaction.transactionDate)
            if let postedDate = transaction.postedDate {
                $0.postedDate = Google_Protobuf_Timestamp(date: postedDate)
            }
            $0.status = Financekit_V1_TransactionStatus(domain: transaction.status)
        }
    }

    private static func unsignedDecimalString(_ amount: Decimal) -> String {
        var value = amount < 0 ? -amount : amount
        return NSDecimalString(&value, Locale(identifier: "en_US_POSIX"))
    }
}

extension Financekit_V1_TransactionStatus {
    init(domain status: WalletTransaction.Status) {
        switch status {
        case .authorized: self = .authorized
        case .pending: self = .pending
        case .booked: self = .booked
        case .rejected: self = .rejected
        }
    }
}
