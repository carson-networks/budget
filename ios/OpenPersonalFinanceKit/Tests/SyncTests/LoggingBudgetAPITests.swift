import Domain
import Fakes
import Foundation
import Sync
import Testing

struct LoggingBudgetAPITests {
    private let endpoint = URL(string: "https://budget.example.com/api")!

    @Test func recordsSuccessfulGetStatus() async throws {
        let inner = FakeBudgetAPI(statusResult: .success(ServerStatus(keyName: "Phone", serverVersion: "0.30.0")))
        let log = InMemoryCallLogStore()
        let api = LoggingBudgetAPI(inner: inner, callLog: log)

        let status = try await api.getStatus(endpoint: endpoint, apiKey: "secret-key")
        #expect(status.serverVersion == "0.30.0")

        let entries = await log.entries()
        #expect(entries.count == 1)
        #expect(entries[0].method == "GetStatus")
        #expect(entries[0].outcome == .success)
        #expect(entries[0].summary == "0.30.0")
        #expect(entries[0].durationMs >= 0)
    }

    @Test(arguments: [
        (BudgetAPIError.unauthenticated, APICallEntry.Outcome.unauthenticated, "unauthenticated"),
        (BudgetAPIError.unimplemented, APICallEntry.Outcome.unimplemented, "unimplemented"),
        (BudgetAPIError.aborted, APICallEntry.Outcome.failed, "aborted"),
        (BudgetAPIError.invalidArgument, APICallEntry.Outcome.failed, "invalid argument"),
        (BudgetAPIError.unreachable("timed out"), APICallEntry.Outcome.unreachable, "unreachable"),
        (BudgetAPIError.other("boom"), APICallEntry.Outcome.failed, "failed"),
    ])
    func recordsFailedGetStatusAndRethrows(
        error: BudgetAPIError,
        expectedOutcome: APICallEntry.Outcome,
        expectedSummary: String
    ) async {
        let inner = FakeBudgetAPI(statusResult: .failure(error))
        let log = InMemoryCallLogStore()
        let api = LoggingBudgetAPI(inner: inner, callLog: log)

        await #expect(throws: error) {
            _ = try await api.getStatus(endpoint: endpoint, apiKey: "secret-key")
        }

        let entries = await log.entries()
        #expect(entries.count == 1)
        #expect(entries[0].method == "GetStatus")
        #expect(entries[0].outcome == expectedOutcome)
        #expect(entries[0].summary == expectedSummary)
    }

    @Test func recordsListLinkAndUnlinkAccountCalls() async throws {
        let inner = FakeBudgetAPI()
        let log = InMemoryCallLogStore()
        let api = LoggingBudgetAPI(inner: inner, callLog: log)
        let fkID = UUID()

        _ = try await api.listAccounts(endpoint: endpoint, apiKey: "secret-key")
        _ = try await api.linkAccount(
            endpoint: endpoint,
            apiKey: "secret-key",
            link: AccountLink(
                financeKitAccountID: fkID,
                target: .existingAccount(UUID()),
                takeOver: true
            )
        )
        try await api.unlinkAccount(endpoint: endpoint, apiKey: "secret-key", financeKitAccountID: fkID)

        let entries = await log.entries()
        #expect(entries.map(\.method) == ["ListAccounts", "LinkAccount", "UnlinkAccount"])
        #expect(entries.map(\.outcome) == [.success, .success, .success])
        #expect(entries.map(\.summary) == ["0 account(s)", "take over", "unlinked"])
    }

    @Test func recordsPushChangesAndResetAccountSyncCounts() async throws {
        let fkID = UUID()
        let budgetAccount = BudgetAccount(
            id: UUID(),
            name: "Apple Card",
            type: .creditCards,
            subType: "apple_card",
            financeKitAccountIDs: [fkID],
            ownerKeyName: "Phone",
            ownedByCaller: true,
            syncStates: [AccountSyncState(financeKitAccountID: fkID, syncVersion: 1)]
        )
        let inner = FakeBudgetAPI(accounts: [budgetAccount])
        let log = InMemoryCallLogStore()
        let api = LoggingBudgetAPI(inner: inner, callLog: log)

        let tx = WalletTransaction(
            id: UUID(),
            accountID: fkID,
            amount: Decimal(10),
            currencyCode: "USD",
            creditDebitIndicator: .debit,
            transactionDescription: "Coffee",
            originalTransactionDescription: "COFFEE",
            merchantName: "Blue Bottle",
            transactionType: .pointOfSale,
            status: .booked,
            transactionDate: Date()
        )
        let result = try await api.pushChanges(
            endpoint: endpoint,
            apiKey: "secret-key",
            request: PushChangesRequest(financeKitAccountID: fkID, upserted: [tx], expectedSyncVersion: 1)
        )
        #expect(result.inserted == 1)

        let resetVersion = try await api.resetAccountSync(
            endpoint: endpoint, apiKey: "secret-key", financeKitAccountID: fkID)
        #expect(resetVersion == 3)

        let entries = await log.entries()
        #expect(entries.map(\.method) == ["PushChanges", "ResetAccountSync"])
        #expect(entries.map(\.summary) == ["+1 ~0 -0 =0", "reset (v3)"])
        #expect(!entries[0].summary.contains("Blue Bottle"))
        #expect(!entries[0].summary.contains("10"))
    }
}
