import Foundation

public struct AccountRow: Equatable, Identifiable, Sendable {
    public enum State: Equatable, Sendable {
        case notAdded
        case syncing
        case syncedByOther(ownerKeyName: String)
        case removedFromWallet
        case deletedOnServer
    }

    public let id: String
    public let displayName: String
    public let institutionName: String?
    public let walletAccount: WalletAccount?
    public let serverAccount: BudgetAccount?
    public let state: State
    public let linkableExistingAccounts: [BudgetAccount]

    public init(
        id: String,
        displayName: String,
        institutionName: String?,
        walletAccount: WalletAccount?,
        serverAccount: BudgetAccount?,
        state: State,
        linkableExistingAccounts: [BudgetAccount]
    ) {
        self.id = id
        self.displayName = displayName
        self.institutionName = institutionName
        self.walletAccount = walletAccount
        self.serverAccount = serverAccount
        self.state = state
        self.linkableExistingAccounts = linkableExistingAccounts
    }

    // FinanceKit ID to send when unlinking this row, whether still in Wallet or removed from it.
    public var unlinkableFinanceKitAccountID: UUID? {
        walletAccount?.id ?? serverAccount?.financeKitAccountIDs.first
    }
}
