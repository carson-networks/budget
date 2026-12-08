import Foundation

public enum AccountJoin {
    public enum State: Equatable, Sendable {
        case notAdded(WalletAccount)
        case syncing(WalletAccount, BudgetAccount)
        case syncedByOther(WalletAccount, BudgetAccount, ownerKeyName: String)
        case removedFromWallet(BudgetAccount)
    }

    public struct Row: Identifiable, Equatable, Sendable {
        public let id: String
        public let state: State

        public init(id: String, state: State) {
            self.id = id
            self.state = state
        }
    }

    public static func join(
        walletAccounts: [WalletAccount],
        budgetAccounts: [BudgetAccount]
    ) -> [Row] {
        let walletIDs = Set(walletAccounts.map(\.id))
        var rows: [Row] = []

        for wallet in walletAccounts {
            if let budget = budgetAccounts.first(where: { $0.financeKitAccountIDs.contains(wallet.id) }) {
                let state: State =
                    if isActivelySyncedOnDevice(walletID: wallet.id, budget: budget) {
                        .syncing(wallet, budget)
                    } else {
                        .syncedByOther(wallet, budget, ownerKeyName: budget.ownerKeyName)
                    }
                rows.append(Row(id: "wallet-\(wallet.id.uuidString)", state: state))
            } else {
                rows.append(Row(id: "wallet-\(wallet.id.uuidString)", state: .notAdded(wallet)))
            }
        }

        for budget in budgetAccounts where budget.ownedByCaller {
            let stillInWallet = budget.financeKitAccountIDs.contains(where: { walletIDs.contains($0) })
            if !stillInWallet {
                rows.append(Row(id: "budget-\(budget.id.uuidString)", state: .removedFromWallet(budget)))
            }
        }

        return rows
    }

    public static func linkCandidates(
        for walletAccount: WalletAccount,
        in budgetAccounts: [BudgetAccount],
        walletAccounts: [WalletAccount]
    ) -> [BudgetAccount] {
        let walletIDs = Set(walletAccounts.map(\.id))
        let targetType = walletAccount.budgetAccountType
        return budgetAccounts.filter { budget in
            budget.type == targetType
                && !budget.financeKitAccountIDs.contains(where: { walletIDs.contains($0) })
        }
    }

    private static func isActivelySyncedOnDevice(walletID: UUID, budget: BudgetAccount) -> Bool {
        guard budget.ownedByCaller else { return false }
        guard !budget.syncStates.isEmpty else { return true }
        return budget.syncStates.contains { $0.financeKitAccountID == walletID }
    }
}
