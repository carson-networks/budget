import Domain
import Fakes
import Features
import Foundation
import Testing

struct AccountsModelTests {
    private static let endpoint = URL(string: "https://budget.example.com/api")!

    private static func makeSettingsStore() -> InMemorySettingsStore {
        InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "secret-key"))
    }

    @Test func joinsWalletAndServerAccountsIntoFourStates() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let savings = try #require(walletAccounts.first { $0.kind == .asset })
        let removedID = UUID()

        let serverAccounts = [
            BudgetAccount(
                id: UUID(),
                name: "Apple Card",
                type: .creditCards,
                subType: "apple_card",
                financeKitAccountIDs: [card.id],
                ownerKeyName: "My iPhone",
                ownedByCaller: true
            ),
            BudgetAccount(
                id: UUID(),
                name: "Joint Savings",
                type: .cash,
                subType: "apple_savings",
                financeKitAccountIDs: [savings.id],
                ownerKeyName: "Partner's iPhone",
                ownedByCaller: false
            ),
            BudgetAccount(
                id: UUID(),
                name: "Old Account",
                type: .cash,
                subType: "apple_cash",
                financeKitAccountIDs: [removedID],
                ownerKeyName: "My iPhone",
                ownedByCaller: true
            ),
        ]
        let api = FakeBudgetAPI(listAccountsResult: .success(serverAccounts))
        let model = AccountsModel(source: source, api: api, settingsStore: Self.makeSettingsStore())

        await model.load()

        #expect(model.failure == nil)
        #expect(model.rows.count == 3)
        if case .syncing(let w, let b) = model.rows[0].state {
            #expect(w.id == card.id)
            #expect(b.name == "Apple Card")
        } else {
            Issue.record("Expected syncing state for Apple Card")
        }
        if case .syncedByOther(let w, _, let owner) = model.rows[1].state {
            #expect(w.id == savings.id)
            #expect(owner == "Partner's iPhone")
        } else {
            Issue.record("Expected syncedByOther state for Savings")
        }
        if case .removedFromWallet(let b) = model.rows[2].state {
            #expect(b.name == "Old Account")
        } else {
            Issue.record("Expected removedFromWallet state")
        }
    }

    @Test func addNewAccountUsesDisplayNameWhenBlankAndCustomNameWhenProvided() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let savings = try #require(walletAccounts.first { $0.kind == .asset })
        let api = FakeBudgetAPI()
        let model = AccountsModel(source: source, api: api, settingsStore: Self.makeSettingsStore())
        await model.load()

        let ok1 = await model.addNewAccount(walletAccount: card, customName: "   ")
        let ok2 = await model.addNewAccount(walletAccount: savings, customName: "Emergency Fund")

        #expect(ok1)
        #expect(ok2)
        let calls = await api.linkAccountCalls
        #expect(calls.count == 2)
        #expect(
            calls[0].link
                == AccountLink(
                    financeKitAccountID: card.id,
                    target: .newAccount(
                        AccountLink.NewAccount(
                            name: "Apple Card",
                            type: .creditCards,
                            subType: .appleCard,
                            currencyCode: "USD",
                            institutionName: card.institutionName
                        )
                    ),
                    takeOver: false
                ))
        #expect(
            calls[1].link
                == AccountLink(
                    financeKitAccountID: savings.id,
                    target: .newAccount(
                        AccountLink.NewAccount(
                            name: "Emergency Fund",
                            type: .cash,
                            subType: .appleSavings,
                            currencyCode: "USD",
                            institutionName: savings.institutionName
                        )
                    ),
                    takeOver: false
                ))
    }

    @Test func linkToExistingAndTakeOverSendTakeOverFlag() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let existingID = UUID()
        let existingBudget = BudgetAccount(
            id: existingID,
            name: "Shared Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [UUID()],
            ownerKeyName: "Other Phone",
            ownedByCaller: false
        )
        let api = FakeBudgetAPI(listAccountsResult: .success([existingBudget]))
        let model = AccountsModel(source: source, api: api, settingsStore: Self.makeSettingsStore())
        await model.load()

        #expect(model.linkCandidates(for: card) == [existingBudget])

        let linked = await model.linkToExistingAccount(walletAccount: card, existingAccountID: existingID)
        #expect(linked)
        await model.takeOver(walletAccount: card, budgetAccount: existingBudget)

        let calls = await api.linkAccountCalls
        #expect(calls.count == 2)
        #expect(
            calls[0].link
                == AccountLink(financeKitAccountID: card.id, target: .existingAccount(existingID), takeOver: true))
        #expect(
            calls[1].link
                == AccountLink(financeKitAccountID: card.id, target: .existingAccount(existingID), takeOver: true))
    }

    @Test func unlinkCallsUnlinkAccountAndHandlesErrors() async throws {
        let source = FakeFinanceDataSource.sample()
        let walletAccounts = try await source.accounts()
        let card = try #require(walletAccounts.first { $0.kind == .liability })
        let api = FakeBudgetAPI()
        let model = AccountsModel(source: source, api: api, settingsStore: Self.makeSettingsStore())
        await model.load()

        await model.unlink(financeKitAccountID: card.id)
        let unlinks = await api.unlinkAccountCalls
        #expect(unlinks.count == 1)
        #expect(unlinks[0].financeKitAccountID == card.id)
        #expect(model.actionError == nil)

        await api.setUnlinkAccountResult(.failure(.notFound))
        await model.unlink(financeKitAccountID: card.id)
        #expect(model.actionError != nil)
        model.dismissActionError()
        #expect(model.actionError == nil)
    }

    @Test func reportsUnauthenticatedAndUnreachableFailures() async {
        let source = FakeFinanceDataSource.sample()
        let api = FakeBudgetAPI(listAccountsResult: .failure(.unauthenticated))
        let model = AccountsModel(source: source, api: api, settingsStore: Self.makeSettingsStore())

        await model.load()
        #expect(model.failure == .unauthenticated)

        await api.setListAccountsResult(.failure(.unreachable("offline")))
        await model.load()
        #expect(model.failure == .unreachable("offline"))
    }
}
