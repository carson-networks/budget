import Domain
import Foundation

extension BudgetAccountType {
    init(wire: Account_V1_AccountType) {
        switch wire {
        case .creditCards:
            self = .creditCards
        case .cash, .unspecified, .UNRECOGNIZED:
            self = .cash
        }
    }

    var wire: Account_V1_AccountType {
        switch self {
        case .cash:
            .cash
        case .creditCards:
            .creditCards
        }
    }
}

extension BudgetAccount {
    init(wire: Financekit_V1_LinkedAccount) {
        self.init(
            id: wire.account.id,
            name: wire.account.name,
            type: BudgetAccountType(wire: wire.account.type),
            subType: wire.account.subType,
            financeKitAccountIDs: wire.financekitAccountIds.compactMap(UUID.init(uuidString:)),
            ownerKeyName: wire.ownerKeyName,
            ownedByCaller: wire.ownedByCaller
        )
    }
}
