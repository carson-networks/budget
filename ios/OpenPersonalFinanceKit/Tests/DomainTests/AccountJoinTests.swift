import Domain
import Foundation
import Testing

struct AccountJoinTests {
    private let cardWalletID = UUID()
    private let savingsWalletID = UUID()
    private let cashWalletID = UUID()
    private let removedWalletID = UUID()

    @Test func joinsAllFourStates() {
        let cardWallet = WalletAccount(
            id: cardWalletID,
            displayName: "Apple Card",
            institutionName: "Apple",
            kind: .liability,
            currencyCode: "USD"
        )
        let savingsWallet = WalletAccount(
            id: savingsWalletID,
            displayName: "Savings",
            institutionName: "Apple",
            kind: .asset,
            currencyCode: "USD"
        )
        let cashWallet = WalletAccount(
            id: cashWalletID,
            displayName: "Apple Cash",
            institutionName: "Apple",
            kind: .asset,
            currencyCode: "USD"
        )

        let cardBudget = BudgetAccount(
            id: UUID(),
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [cardWalletID],
            ownerKeyName: "My iPhone",
            ownedByCaller: true
        )
        let savingsBudget = BudgetAccount(
            id: UUID(),
            name: "Joint Savings",
            type: .cash,
            subType: "apple_savings",
            financeKitAccountIDs: [savingsWalletID],
            ownerKeyName: "Partner's iPhone",
            ownedByCaller: false
        )
        let removedBudget = BudgetAccount(
            id: UUID(),
            name: "Old Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [removedWalletID],
            ownerKeyName: "My iPhone",
            ownedByCaller: true
        )
        let otherPhoneOnlyBudget = BudgetAccount(
            id: UUID(),
            name: "Partner's Cash",
            type: .cash,
            subType: "apple_cash",
            financeKitAccountIDs: [UUID()],
            ownerKeyName: "Partner's iPhone",
            ownedByCaller: false
        )

        let rows = AccountJoin.join(
            walletAccounts: [cardWallet, savingsWallet, cashWallet],
            budgetAccounts: [cardBudget, savingsBudget, removedBudget, otherPhoneOnlyBudget]
        )

        #expect(
            rows.map(\.state) == [
                .syncing(cardWallet, cardBudget),
                .syncedByOther(savingsWallet, savingsBudget, ownerKeyName: "Partner's iPhone"),
                .notAdded(cashWallet),
                .removedFromWallet(removedBudget),
            ])
    }

    @Test func linkCandidatesIncludeBackupRestoredOwnedAccountMissingFromDeviceWallet() {
        let cashWallet = WalletAccount(
            id: cashWalletID,
            displayName: "Apple Cash",
            institutionName: "Apple",
            kind: .asset,
            currencyCode: "USD"
        )
        let savingsWallet = WalletAccount(
            id: savingsWalletID,
            displayName: "Savings",
            institutionName: "Apple",
            kind: .asset,
            currencyCode: "USD"
        )

        let matchedOtherPhone = BudgetAccount(
            id: UUID(),
            name: "Matched Savings",
            type: .cash,
            subType: "apple_savings",
            financeKitAccountIDs: [savingsWalletID],
            ownerKeyName: "Partner",
            ownedByCaller: false
        )
        let matchedOwnedSavings = BudgetAccount(
            id: UUID(),
            name: "My Active Savings",
            type: .cash,
            subType: "apple_savings",
            financeKitAccountIDs: [savingsWalletID],
            ownerKeyName: "Me",
            ownedByCaller: true
        )
        let unmatchedOtherCash = BudgetAccount(
            id: UUID(),
            name: "Partner's Apple Cash",
            type: .cash,
            subType: "apple_cash",
            financeKitAccountIDs: [UUID()],
            ownerKeyName: "Partner",
            ownedByCaller: false
        )
        let unmatchedOtherCard = BudgetAccount(
            id: UUID(),
            name: "Partner's Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [UUID()],
            ownerKeyName: "Partner",
            ownedByCaller: false
        )
        let backupRestoredOwnedCash = BudgetAccount(
            id: UUID(),
            name: "My Cash",
            type: .cash,
            subType: "apple_cash",
            financeKitAccountIDs: [UUID()],
            ownerKeyName: "Me",
            ownedByCaller: true
        )

        let candidates = AccountJoin.linkCandidates(
            for: cashWallet,
            in: [
                matchedOtherPhone,
                matchedOwnedSavings,
                unmatchedOtherCash,
                unmatchedOtherCard,
                backupRestoredOwnedCash,
            ],
            walletAccounts: [cashWallet, savingsWallet]
        )

        #expect(candidates == [unmatchedOtherCash, backupRestoredOwnedCash])
    }

    @Test func retiredDeviceLinkWithSameRestoredKeyShowsAsSyncedByOther() {
        let oldDeviceWallet = WalletAccount(
            id: cardWalletID,
            displayName: "Apple Card",
            institutionName: "Apple",
            kind: .liability,
            currencyCode: "USD"
        )
        let newDeviceWalletID = UUID()
        let takenOverBudget = BudgetAccount(
            id: UUID(),
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [cardWalletID, newDeviceWalletID],
            ownerKeyName: "My iPhone",
            ownedByCaller: true,
            syncStates: [AccountSyncState(financeKitAccountID: newDeviceWalletID, syncVersion: 3)]
        )

        let rows = AccountJoin.join(
            walletAccounts: [oldDeviceWallet],
            budgetAccounts: [takenOverBudget]
        )

        #expect(
            rows.map(\.state) == [
                .syncedByOther(oldDeviceWallet, takenOverBudget, ownerKeyName: "My iPhone")
            ])
    }

    @Test func walletAccountMapsBudgetTypeAndSubType() {
        let card = WalletAccount(
            id: cardWalletID, displayName: "Apple Card", institutionName: "Apple", kind: .liability, currencyCode: "USD"
        )
        let savings = WalletAccount(
            id: savingsWalletID, displayName: "Savings", institutionName: "Apple", kind: .asset, currencyCode: "USD"
        )
        let cash = WalletAccount(
            id: cashWalletID, displayName: "Apple\u{00A0}Cash", institutionName: "Apple", kind: .asset,
            currencyCode: "USD"
        )

        #expect(card.budgetAccountType == .creditCards)
        #expect(card.budgetAccountSubType == .appleCard)
        #expect(savings.budgetAccountType == .cash)
        #expect(savings.budgetAccountSubType == .appleSavings)
        #expect(cash.budgetAccountType == .cash)
        #expect(cash.budgetAccountSubType == .appleCash)
    }
}
