import Foundation

public struct BudgetAccount: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let type: BudgetAccountType
    public let subType: String
    public let financeKitAccountIDs: [UUID]
    public let ownerKeyName: String
    public let ownedByCaller: Bool

    public init(
        id: String,
        name: String,
        type: BudgetAccountType,
        subType: String,
        financeKitAccountIDs: [UUID],
        ownerKeyName: String,
        ownedByCaller: Bool
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.subType = subType
        self.financeKitAccountIDs = financeKitAccountIDs
        self.ownerKeyName = ownerKeyName
        self.ownedByCaller = ownedByCaller
    }
}
