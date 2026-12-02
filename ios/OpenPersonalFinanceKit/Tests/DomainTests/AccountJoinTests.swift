import Domain
import Foundation
import Testing

@Suite("AccountJoin")
struct AccountJoinTests {
    private static let cardID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private static let cashID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    private static let savingsID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    private static let otherPhoneCardID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
    private static let removedID = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!

    private static let cardWallet = WalletAccount(
        id: cardID,
        displayName: "Apple Card",
        institutionName: "Apple",
        kind: .liability,
        currencyCode: "USD"
    )
    private static let cashWallet = WalletAccount(
        id: cashID,
        displayName: "Apple\u{00A0}Cash",
        institutionName: "Apple",
        kind: .asset,
        currencyCode: "USD"
    )
    private static let savingsWallet = WalletAccount(
        id: savingsID,
        displayName: "Apple\u{00A0}Savings",
        institutionName: "Apple",
        kind: .asset,
        currencyCode: "USD"
    )

    @Test("Derives all five row states from wallet, server and tracked IDs")
    func derivesAllRowStates() {
        let ownedCard = BudgetAccount(
            id: "budget-card",
            name: "Household Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [Self.cardID],
            ownerKeyName: "Carson's iPhone",
            ownedByCaller: true
        )
        let otherPhoneSavings = BudgetAccount(
            id: "budget-savings",
            name: "Apple Savings",
            type: .cash,
            subType: "apple_savings",
            financeKitAccountIDs: [Self.otherPhoneCardID],
            ownerKeyName: "Partner's iPhone",
            ownedByCaller: false
        )
        let removedAccount = BudgetAccount(
            id: "budget-removed",
            name: "Old Cash",
            type: .cash,
            subType: "apple_cash",
            financeKitAccountIDs: [Self.removedID],
            ownerKeyName: "Carson's iPhone",
            ownedByCaller: true
        )

        let rows = AccountJoin.rows(
            walletAccounts: [Self.cardWallet, Self.cashWallet, Self.savingsWallet],
            serverAccounts: [ownedCard, otherPhoneSavings, removedAccount],
            trackedAccountIDs: [Self.savingsID]
        )

        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        #expect(rows.count == 5)

        let syncingRow = byID["wallet:\(Self.cardID.uuidString)"]
        #expect(syncingRow?.state == .syncing)
        #expect(syncingRow?.displayName == "Household Apple Card")
        #expect(syncingRow?.linkableExistingAccounts.isEmpty == true)

        let notAddedRow = byID["wallet:\(Self.cashID.uuidString)"]
        #expect(notAddedRow?.state == .notAdded)
        #expect(notAddedRow?.linkableExistingAccounts == [otherPhoneSavings])

        let deletedRow = byID["wallet:\(Self.savingsID.uuidString)"]
        #expect(deletedRow?.state == .deletedOnServer)
        #expect(deletedRow?.linkableExistingAccounts == [otherPhoneSavings])

        let removedRow = byID["server:budget-removed"]
        #expect(removedRow?.state == .removedFromWallet)
        #expect(removedRow?.unlinkableFinanceKitAccountID == Self.removedID)

        let syncedByOtherRow = byID["server:budget-savings"]
        #expect(syncedByOtherRow?.state == .syncedByOther(ownerKeyName: "Partner's iPhone"))
        #expect(syncedByOtherRow?.walletAccount == nil)
    }

    @Test("Matched wallet account owned by another key is Synced by that key")
    func matchedWalletOwnedByOther() {
        let serverCard = BudgetAccount(
            id: "budget-card",
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [Self.cardID],
            ownerKeyName: "Old Key",
            ownedByCaller: false
        )

        let rows = AccountJoin.rows(
            walletAccounts: [Self.cardWallet],
            serverAccounts: [serverCard]
        )

        #expect(rows.count == 1)
        #expect(rows[0].state == .syncedByOther(ownerKeyName: "Old Key"))
        #expect(rows[0].walletAccount == Self.cardWallet)
        #expect(
            AccountJoin.takeOverCandidates(
                for: rows[0],
                walletAccounts: [Self.cardWallet, Self.cashWallet],
                serverAccounts: [serverCard]
            ) == [Self.cardWallet]
        )
    }

    @Test("Linkable existing accounts only include unowned unmatched server accounts of matching type")
    func linkableExistingAccountsFiltersByTypeAndOwnership() {
        let unownedCard = BudgetAccount(
            id: "unowned-card",
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [Self.otherPhoneCardID],
            ownerKeyName: "Other Phone",
            ownedByCaller: false
        )
        let ownedCash = BudgetAccount(
            id: "owned-cash",
            name: "Owned Cash",
            type: .cash,
            subType: "apple_cash",
            financeKitAccountIDs: [Self.removedID],
            ownerKeyName: "This Phone",
            ownedByCaller: true
        )

        let rows = AccountJoin.rows(
            walletAccounts: [Self.cardWallet, Self.cashWallet],
            serverAccounts: [unownedCard, ownedCash]
        )

        let cardRow = rows.first { $0.walletAccount?.id == Self.cardID }
        let cashRow = rows.first { $0.walletAccount?.id == Self.cashID }
        #expect(cardRow?.linkableExistingAccounts == [unownedCard])
        #expect(cashRow?.linkableExistingAccounts.isEmpty == true)
    }

    @Test("Take over candidates for server-only account returns unlinked wallet accounts of same type")
    func takeOverCandidatesForServerOnlyAccount() {
        let unownedCash = BudgetAccount(
            id: "unowned-cash",
            name: "Shared Savings",
            type: .cash,
            subType: "apple_savings",
            financeKitAccountIDs: [Self.otherPhoneCardID],
            ownerKeyName: "Other Phone",
            ownedByCaller: false
        )

        let rows = AccountJoin.rows(
            walletAccounts: [Self.cardWallet, Self.cashWallet, Self.savingsWallet],
            serverAccounts: [unownedCash]
        )
        let serverRow = rows.first { $0.id == "server:unowned-cash" }
        #expect(serverRow != nil)
        if let serverRow {
            let candidates = AccountJoin.takeOverCandidates(
                for: serverRow,
                walletAccounts: [Self.cardWallet, Self.cashWallet, Self.savingsWallet],
                serverAccounts: [unownedCash]
            )
            #expect(candidates == [Self.cashWallet, Self.savingsWallet])
        }
    }

    @Test("Unlinked server account does not produce a Synced by Another Device row")
    func unlinkedServerAccountExcludedFromRowsButLinkable() {
        let unlinkedCard = BudgetAccount(
            id: "unlinked-card",
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [],
            ownerKeyName: "",
            ownedByCaller: false
        )

        let rows = AccountJoin.rows(
            walletAccounts: [Self.cardWallet],
            serverAccounts: [unlinkedCard]
        )

        #expect(rows.count == 1)
        #expect(rows[0].id == "wallet:\(Self.cardID.uuidString)")
        #expect(rows[0].state == .notAdded)
        #expect(rows[0].linkableExistingAccounts == [unlinkedCard])
    }

    @Test("Revoked-key server account becomes Not Added and remains linkable without Deleted on Server")
    func revokedKeyServerAccountIsNotAddedAndLinkable() {
        let revokedCard = BudgetAccount(
            id: "revoked-card",
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [Self.cardID],
            ownerKeyName: "",
            ownedByCaller: false
        )

        let rows = AccountJoin.rows(
            walletAccounts: [Self.cardWallet],
            serverAccounts: [revokedCard],
            trackedAccountIDs: [Self.cardID]
        )

        #expect(rows.count == 1)
        #expect(rows[0].id == "wallet:\(Self.cardID.uuidString)")
        #expect(rows[0].state == .notAdded)
        #expect(rows[0].linkableExistingAccounts == [revokedCard])
    }

    @Test(
        "Maps each Wallet account to its budget subtype",
        arguments: [
            ("Apple Card", WalletAccount.Kind.liability, BudgetAccountSubType.appleCard),
            ("Apple\u{00A0}Cash", .asset, .appleCash),
            ("Apple Cash", .asset, .appleCash),
            ("Savings", .asset, .appleSavings),
            ("Apple\u{00A0}Savings", .asset, .appleSavings),
            ("Apple Savings", .asset, .appleSavings),
            ("High-Yield SAVINGS", .asset, .appleSavings),
            ("Personal Asset", .asset, .appleCash),
        ]
    )
    func walletSubType(displayName: String, kind: WalletAccount.Kind, expected: BudgetAccountSubType) {
        let account = WalletAccount(
            id: Self.cashID,
            displayName: displayName,
            institutionName: "Apple",
            kind: kind,
            currencyCode: "USD"
        )
        #expect(account.budgetSubType == expected)
    }
}
