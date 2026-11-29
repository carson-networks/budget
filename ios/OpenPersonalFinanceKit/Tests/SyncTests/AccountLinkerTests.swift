import Domain
import Fakes
import Foundation
import Sync
import Testing

@Suite("AccountLinker")
struct AccountLinkerTests {
    private static let cardID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private static let savingsID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

    private func makeSettings() throws -> ServerSettings {
        let endpoint = try #require(URL(string: "https://budget.example.com/api"))
        return ServerSettings(endpoint: endpoint, apiKey: "secret-key")
    }

    @Test("loadAccounts returns server accounts and locally tracked token IDs")
    func loadAccountsReturnsSnapshot() async throws {
        let serverAccount = BudgetAccount(
            id: "acct-1",
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [Self.cardID],
            ownerKeyName: "Carson's iPhone",
            ownedByCaller: true
        )
        let settings = try makeSettings()
        let settingsStore = InMemorySettingsStore(settings: settings)
        let api = FakeBudgetAPI(listAccountsResult: .success([serverAccount]))
        let tokens = InMemoryTokenStore()
        await tokens.save(AccountTokens(transactionToken: Data("t1".utf8)), for: Self.cardID)
        await tokens.save(AccountTokens(transactionToken: Data("t2".utf8)), for: Self.savingsID)
        let linker = AccountLinker(settings: settingsStore, api: api, tokens: tokens)

        let snapshot = try await linker.loadAccounts()

        #expect(snapshot.serverAccounts == [serverAccount])
        #expect(snapshot.trackedAccountIDs == [Self.cardID, Self.savingsID])
        #expect(
            await api.listAccountsCalls == [
                FakeBudgetAPI.StatusCall(endpoint: settings.endpoint, apiKey: settings.apiKey)
            ]
        )
    }

    @Test("linkAccount forwards request with saved settings")
    func linkAccountForwardsRequest() async throws {
        let settings = try makeSettings()
        let settingsStore = InMemorySettingsStore(settings: settings)
        let api = FakeBudgetAPI(linkAccountResult: .success("acct-created"))
        let tokens = InMemoryTokenStore()
        let linker = AccountLinker(settings: settingsStore, api: api, tokens: tokens)
        let link = AccountLink(
            financeKitAccountID: Self.cardID,
            target: .new(
                AccountLink.NewAccount(
                    name: "Apple Card",
                    type: .creditCards,
                    subType: .appleCard,
                    currencyCode: "USD",
                    institutionName: "Apple"
                )
            )
        )

        let id = try await linker.linkAccount(link)

        #expect(id == "acct-created")
        #expect(
            await api.linkAccountCalls == [
                FakeBudgetAPI.LinkAccountCall(
                    endpoint: settings.endpoint,
                    apiKey: settings.apiKey,
                    link: link
                )
            ]
        )
    }

    @Test("unlinkAccount calls server and clears only that account's tokens")
    func unlinkAccountClearsOnlyThatAccountsTokens() async throws {
        let settings = try makeSettings()
        let settingsStore = InMemorySettingsStore(settings: settings)
        let api = FakeBudgetAPI()
        let tokens = InMemoryTokenStore()
        await tokens.save(AccountTokens(transactionToken: Data("t1".utf8)), for: Self.cardID)
        await tokens.save(AccountTokens(transactionToken: Data("t2".utf8)), for: Self.savingsID)
        let linker = AccountLinker(settings: settingsStore, api: api, tokens: tokens)

        try await linker.unlinkAccount(financeKitAccountID: Self.cardID)

        #expect(
            await api.unlinkAccountCalls == [
                FakeBudgetAPI.UnlinkAccountCall(
                    endpoint: settings.endpoint,
                    apiKey: settings.apiKey,
                    financeKitAccountID: Self.cardID
                )
            ]
        )
        #expect(await tokens.tokens(for: Self.cardID) == .empty)
        #expect(await tokens.tokens(for: Self.savingsID).transactionToken == Data("t2".utf8))
    }

    @Test("unlinkAccount keeps tokens when the server rejects the request")
    func unlinkAccountFailureKeepsTokens() async throws {
        let settings = try makeSettings()
        let settingsStore = InMemorySettingsStore(settings: settings)
        let api = FakeBudgetAPI(unlinkAccountResult: .failure(.unreachable("offline")))
        let tokens = InMemoryTokenStore()
        await tokens.save(AccountTokens(transactionToken: Data("t1".utf8)), for: Self.cardID)
        let linker = AccountLinker(settings: settingsStore, api: api, tokens: tokens)

        await #expect(throws: AccountLinkingError.unreachable("offline")) {
            try await linker.unlinkAccount(financeKitAccountID: Self.cardID)
        }
        #expect(await tokens.tokens(for: Self.cardID).transactionToken == Data("t1".utf8))
    }

    @Test("Throws notConfigured when no server settings are saved")
    func throwsNotConfiguredWithoutSettings() async {
        let linker = AccountLinker(
            settings: InMemorySettingsStore(settings: nil),
            api: FakeBudgetAPI(),
            tokens: InMemoryTokenStore()
        )

        await #expect(throws: AccountLinkingError.notConfigured) {
            try await linker.loadAccounts()
        }
    }

    @Test(
        "Maps every BudgetAPIError to AccountLinkingError",
        arguments: [
            (BudgetAPIError.unauthenticated, AccountLinkingError.unauthenticated),
            (BudgetAPIError.unimplemented, AccountLinkingError.unimplemented),
            (
                BudgetAPIError.failedPrecondition("owned by Phone A"),
                AccountLinkingError.failedPrecondition("owned by Phone A")
            ),
            (BudgetAPIError.unreachable("timeout"), AccountLinkingError.unreachable("timeout")),
            (BudgetAPIError.other("boom"), AccountLinkingError.other("boom")),
        ]
    )
    func mapsAPIErrors(apiError: BudgetAPIError, expected: AccountLinkingError) async throws {
        let settings = try makeSettings()
        let linker = AccountLinker(
            settings: InMemorySettingsStore(settings: settings),
            api: FakeBudgetAPI(listAccountsResult: .failure(apiError)),
            tokens: InMemoryTokenStore()
        )

        await #expect(throws: expected) {
            try await linker.loadAccounts()
        }
    }
}
