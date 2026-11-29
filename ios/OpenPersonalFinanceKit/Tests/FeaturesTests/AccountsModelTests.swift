import Domain
import Fakes
import Features
import Foundation
import Testing

@Suite("AccountsModel")
struct AccountsModelTests {
    private static let cardID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private static let cashID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    private static let otherID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!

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

    private func makeSource(accounts: [WalletAccount] = [cardWallet, cashWallet]) -> FakeFinanceDataSource {
        FakeFinanceDataSource(
            fixture: WalletFixture(
                accounts: [WalletChanges(inserted: accounts)],
                accountHistories: []
            ),
            authorizationStatus: .authorized
        )
    }

    @Test("load joins wallet and server accounts into rows")
    func loadJoinsAccounts() async {
        let linkedCard = BudgetAccount(
            id: "acct-card",
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [Self.cardID],
            ownerKeyName: "Carson's iPhone",
            ownedByCaller: true
        )
        let linker = FakeAccountLinker(
            snapshot: LinkedAccountsSnapshot(serverAccounts: [linkedCard])
        )
        let model = AccountsModel(source: makeSource(), linking: linker)

        await model.load()

        #expect(model.loadError == nil)
        #expect(model.rows.count == 2)
        #expect(model.rows.first { $0.walletAccount?.id == Self.cardID }?.state == .syncing)
        #expect(model.rows.first { $0.walletAccount?.id == Self.cashID }?.state == .notAdded)
    }

    @Test("load surfaces server and FinanceKit errors")
    func loadSurfacesErrors() async {
        let linker = FakeAccountLinker()
        await linker.setSnapshotResult(.failure(AccountLinkingError.unauthenticated))
        let model = AccountsModel(source: makeSource(), linking: linker)

        await model.load()

        #expect(model.loadError == "API key was rejected. Check your key in Settings.")
    }

    @Test("addNewAccount sends liability as creditCards/apple_card and reloads")
    func addNewLiabilityAccount() async {
        let linker = FakeAccountLinker()
        let model = AccountsModel(source: makeSource(), linking: linker)

        let succeeded = await model.addNewAccount(
            walletAccount: Self.cardWallet,
            name: "  Family Card  "
        )

        #expect(succeeded)
        #expect(model.actionError == nil)
        #expect(
            await linker.linkCalls == [
                AccountLink(
                    financeKitAccountID: Self.cardID,
                    target: .new(
                        AccountLink.NewAccount(
                            name: "Family Card",
                            type: .creditCards,
                            subType: .appleCard,
                            currencyCode: "USD",
                            institutionName: "Apple"
                        )
                    )
                )
            ]
        )
    }

    @Test("addNewAccount sends asset with chosen subtype and falls back to displayName when blank")
    func addNewAssetAccount() async {
        let linker = FakeAccountLinker()
        let model = AccountsModel(source: makeSource(), linking: linker)

        let succeeded = await model.addNewAccount(
            walletAccount: Self.cashWallet,
            name: "   ",
            assetSubType: .appleSavings
        )

        #expect(succeeded)
        #expect(
            await linker.linkCalls == [
                AccountLink(
                    financeKitAccountID: Self.cashID,
                    target: .new(
                        AccountLink.NewAccount(
                            name: Self.cashWallet.displayName,
                            type: .cash,
                            subType: .appleSavings,
                            currencyCode: "USD",
                            institutionName: "Apple"
                        )
                    )
                )
            ]
        )
    }

    @Test("linkToExistingAccount sends existing ID with takeOver")
    func linkToExistingAccount() async {
        let linker = FakeAccountLinker()
        let model = AccountsModel(source: makeSource(), linking: linker)

        let succeeded = await model.linkToExistingAccount(
            walletAccount: Self.cardWallet,
            existingAccountID: "acct-existing"
        )

        #expect(succeeded)
        #expect(
            await linker.linkCalls == [
                AccountLink(
                    financeKitAccountID: Self.cardID,
                    target: .existing(accountID: "acct-existing"),
                    takeOver: true
                )
            ]
        )
    }

    @Test("takeOver sends existing ID with takeOver and surfaces failure")
    func takeOverSuccessAndFailure() async {
        let linker = FakeAccountLinker()
        let model = AccountsModel(source: makeSource(), linking: linker)

        let succeeded = await model.takeOver(
            walletAccountID: Self.cardID,
            existingAccountID: "acct-other"
        )
        #expect(succeeded)
        #expect(
            await linker.linkCalls == [
                AccountLink(
                    financeKitAccountID: Self.cardID,
                    target: .existing(accountID: "acct-other"),
                    takeOver: true
                )
            ]
        )

        await linker.setLinkResult(.failure(AccountLinkingError.failedPrecondition("owned by Phone B")))
        let failed = await model.takeOver(
            walletAccountID: Self.cardID,
            existingAccountID: "acct-other"
        )
        #expect(!failed)
        #expect(model.actionError == "owned by Phone B")
    }

    @Test("stopSyncing unlinks account and surfaces failure")
    func stopSyncingSuccessAndFailure() async {
        let linker = FakeAccountLinker()
        let model = AccountsModel(source: makeSource(), linking: linker)

        let succeeded = await model.stopSyncing(financeKitAccountID: Self.cardID)
        #expect(succeeded)
        #expect(await linker.unlinkCalls == [Self.cardID])

        await linker.setUnlinkResult(.failure(AccountLinkingError.unreachable("offline")))
        let failed = await model.stopSyncing(financeKitAccountID: Self.cardID)
        #expect(!failed)
        #expect(model.actionError == "Couldn't reach budget-server: offline")

        model.clearActionError()
        #expect(model.actionError == nil)
    }
}
