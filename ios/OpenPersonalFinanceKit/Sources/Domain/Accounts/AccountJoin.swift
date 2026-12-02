import Foundation

public enum AccountJoin {
    public static func rows(
        walletAccounts: [WalletAccount],
        serverAccounts: [BudgetAccount],
        trackedAccountIDs: Set<UUID> = []
    ) -> [AccountRow] {
        var matchedServerByWalletID: [UUID: BudgetAccount] = [:]
        var matchedServerIDs: Set<String> = []

        for wallet in walletAccounts {
            if let server = serverAccounts.first(where: {
                Self.hasActiveOwner($0) && $0.financeKitAccountIDs.contains(wallet.id)
            }) {
                matchedServerByWalletID[wallet.id] = server
                matchedServerIDs.insert(server.id)
            }
        }

        let unownedUnmatchedServerAccounts = serverAccounts.filter { server in
            !matchedServerIDs.contains(server.id) && !server.ownedByCaller
        }

        let walletRows: [AccountRow] = walletAccounts.map { wallet in
            if let server = matchedServerByWalletID[wallet.id] {
                let state: AccountRow.State =
                    server.ownedByCaller
                    ? .syncing
                    : .syncedByOther(ownerKeyName: server.ownerKeyName)
                return AccountRow(
                    id: "wallet:\(wallet.id.uuidString)",
                    displayName: server.name.isEmpty ? wallet.displayName : server.name,
                    institutionName: wallet.institutionName,
                    walletAccount: wallet,
                    serverAccount: server,
                    state: state,
                    linkableExistingAccounts: []
                )
            }

            let state: AccountRow.State =
                trackedAccountIDs.contains(wallet.id)
                    && !serverAccounts.contains(where: { $0.financeKitAccountIDs.contains(wallet.id) })
                ? .deletedOnServer
                : .notAdded
            let candidates =
                unownedUnmatchedServerAccounts
                .filter { $0.type == wallet.kind.budgetAccountType }
                .sorted(by: Self.budgetAccountOrder)
            return AccountRow(
                id: "wallet:\(wallet.id.uuidString)",
                displayName: wallet.displayName,
                institutionName: wallet.institutionName,
                walletAccount: wallet,
                serverAccount: nil,
                state: state,
                linkableExistingAccounts: candidates
            )
        }
        .sorted(by: Self.rowOrder)

        let serverOnlyRows: [AccountRow] =
            serverAccounts
            .filter { !matchedServerIDs.contains($0.id) && Self.hasActiveOwner($0) }
            .map { server in
                let state: AccountRow.State =
                    server.ownedByCaller
                    ? .removedFromWallet
                    : .syncedByOther(ownerKeyName: server.ownerKeyName)
                return AccountRow(
                    id: "server:\(server.id)",
                    displayName: server.name,
                    institutionName: nil,
                    walletAccount: nil,
                    serverAccount: server,
                    state: state,
                    linkableExistingAccounts: []
                )
            }
            .sorted(by: Self.rowOrder)

        return walletRows + serverOnlyRows
    }

    // Wallet accounts that can take over a server account owned by another key.
    public static func takeOverCandidates(
        for row: AccountRow,
        walletAccounts: [WalletAccount],
        serverAccounts: [BudgetAccount]
    ) -> [WalletAccount] {
        guard case .syncedByOther = row.state, let server = row.serverAccount else {
            return []
        }
        if let wallet = row.walletAccount {
            return [wallet]
        }
        let linkedWalletIDs = Set(serverAccounts.filter(Self.hasActiveOwner).flatMap(\.financeKitAccountIDs))
        return
            walletAccounts
            .filter { !linkedWalletIDs.contains($0.id) && $0.kind.budgetAccountType == server.type }
            .sorted(by: Self.walletAccountOrder)
    }

    private static func hasActiveOwner(_ account: BudgetAccount) -> Bool {
        account.ownedByCaller || !account.ownerKeyName.isEmpty
    }

    private static func rowOrder(_ lhs: AccountRow, _ rhs: AccountRow) -> Bool {
        let comparison = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
        if comparison != .orderedSame {
            return comparison == .orderedAscending
        }
        return lhs.id < rhs.id
    }

    private static func budgetAccountOrder(_ lhs: BudgetAccount, _ rhs: BudgetAccount) -> Bool {
        let comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        if comparison != .orderedSame {
            return comparison == .orderedAscending
        }
        return lhs.id < rhs.id
    }

    private static func walletAccountOrder(_ lhs: WalletAccount, _ rhs: WalletAccount) -> Bool {
        let comparison = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
        if comparison != .orderedSame {
            return comparison == .orderedAscending
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}
