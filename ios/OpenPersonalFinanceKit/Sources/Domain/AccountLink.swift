import Foundation

public struct AccountLink: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        case newAccount(NewAccount)
        case existingAccount(UUID)
    }

    public struct NewAccount: Equatable, Sendable {
        public let name: String
        public let type: BudgetAccountType
        public let subType: BudgetAccountSubType
        public let currencyCode: String
        public let institutionName: String

        public init(
            name: String,
            type: BudgetAccountType,
            subType: BudgetAccountSubType,
            currencyCode: String,
            institutionName: String
        ) {
            self.name = name
            self.type = type
            self.subType = subType
            self.currencyCode = currencyCode
            self.institutionName = institutionName
        }
    }

    public let financeKitAccountID: UUID
    public let target: Target
    public let takeOver: Bool

    public init(financeKitAccountID: UUID, target: Target, takeOver: Bool = false) {
        self.financeKitAccountID = financeKitAccountID
        self.target = target
        self.takeOver = takeOver
    }
}
