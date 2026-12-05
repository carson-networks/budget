import Domain
import Foundation
import SwiftProtobuf

extension AccountSyncState {
    init(wire: Financekit_V1_AccountSyncState) throws {
        guard let financeKitAccountID = UUID(uuidString: wire.financekitAccountID) else {
            throw BudgetAPIError.other("Invalid financekit_account_id in sync_states: \(wire.financekitAccountID)")
        }
        self.init(
            financeKitAccountID: financeKitAccountID,
            transactionToken: wire.hasTransactionToken ? wire.transactionToken : nil,
            syncVersion: wire.syncVersion,
            needsReconcile: wire.needsReconcile
        )
    }
}

extension BudgetAccountType {
    init(wire: Account_V1_AccountType) throws {
        switch wire {
        case .cash:
            self = .cash
        case .creditCards:
            self = .creditCards
        case .unspecified, .UNRECOGNIZED:
            throw BudgetAPIError.other("Unsupported account type: \(wire)")
        }
    }

    var wire: Account_V1_AccountType {
        switch self {
        case .cash: .cash
        case .creditCards: .creditCards
        }
    }
}

extension BudgetAccount {
    init(wire: Financekit_V1_LinkedAccount) throws {
        guard wire.hasAccount, let accountID = UUID(uuidString: wire.account.id) else {
            throw BudgetAPIError.other("LinkedAccount missing valid account id")
        }
        let type = try BudgetAccountType(wire: wire.account.type)
        let financeKitIDs = try wire.financekitAccountIds.map { raw in
            guard let uuid = UUID(uuidString: raw) else {
                throw BudgetAPIError.other("Invalid financekit_account_id: \(raw)")
            }
            return uuid
        }
        let syncStates = try wire.syncStates.map(AccountSyncState.init(wire:))
        self.init(
            id: accountID,
            name: wire.account.name,
            type: type,
            subType: wire.account.subType,
            balance: Decimal(string: wire.account.balance, locale: Locale(identifier: "en_US_POSIX")),
            creditLimit: wire.account.hasCreditLimit
                ? Decimal(string: wire.account.creditLimit, locale: Locale(identifier: "en_US_POSIX")) : nil,
            lastSyncedAt: wire.account.hasLastSyncedAt ? wire.account.lastSyncedAt.date : nil,
            financeKitAccountIDs: financeKitIDs,
            ownerKeyName: wire.ownerKeyName,
            ownedByCaller: wire.ownedByCaller,
            syncStates: syncStates
        )
    }
}
