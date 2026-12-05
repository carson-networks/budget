import Foundation

public enum BudgetAccountType: String, Equatable, Sendable {
    case cash
    case creditCards
}

public enum BudgetAccountSubType: String, Equatable, Sendable {
    case appleCard = "apple_card"
    case appleCash = "apple_cash"
    case appleSavings = "apple_savings"
}

public struct BudgetAccount: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let type: BudgetAccountType
    public let subType: String
    public let balance: Decimal?
    public let creditLimit: Decimal?
    public let lastSyncedAt: Date?
    public let financeKitAccountIDs: [UUID]
    public let ownerKeyName: String
    public let ownedByCaller: Bool
    public let syncStates: [AccountSyncState]

    public init(
        id: UUID,
        name: String,
        type: BudgetAccountType,
        subType: String,
        balance: Decimal? = nil,
        creditLimit: Decimal? = nil,
        lastSyncedAt: Date? = nil,
        financeKitAccountIDs: [UUID],
        ownerKeyName: String,
        ownedByCaller: Bool,
        syncStates: [AccountSyncState] = []
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.subType = subType
        self.balance = balance
        self.creditLimit = creditLimit
        self.lastSyncedAt = lastSyncedAt
        self.financeKitAccountIDs = financeKitAccountIDs
        self.ownerKeyName = ownerKeyName
        self.ownedByCaller = ownedByCaller
        self.syncStates = syncStates
    }
}
