import Foundation

public struct WalletAccount: Equatable, Identifiable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case asset
        case liability

        public var budgetAccountType: BudgetAccountType {
            switch self {
            case .asset: .cash
            case .liability: .creditCards
            }
        }
    }

    public let id: UUID
    public let displayName: String
    public let institutionName: String
    public let kind: Kind
    public let currencyCode: String
    public let creditLimit: Decimal?

    // FinanceKit shares only Apple Card (liability), Apple Cash and Savings (assets).
    public var budgetSubType: BudgetAccountSubType {
        switch kind {
        case .liability: .appleCard
        case .asset: displayName.lowercased().contains("savings") ? .appleSavings : .appleCash
        }
    }

    package init(
        id: UUID,
        displayName: String,
        institutionName: String,
        kind: Kind,
        currencyCode: String,
        creditLimit: Decimal? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.institutionName = institutionName
        self.kind = kind
        self.currencyCode = currencyCode
        self.creditLimit = creditLimit
    }
}
