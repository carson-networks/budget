import Domain
import Fakes
import Foundation
import Testing

struct FakeFinanceDataSourceTests {
    @Test func returnsSnapshotAccountsBalancesAndSortedTransactions() async throws {
        let source = FakeFinanceDataSource.sample()

        let accounts = try await source.accounts()
        #expect(accounts.map(\.displayName) == ["Apple Card", "Savings"])
        #expect(accounts.first?.creditLimit == Decimal(10_000))

        let cardBalance = try #require(try await source.currentBalance(forAccountID: WalletSample.appleCardID))
        #expect(cardBalance.booked?.amount == Decimal(string: "73.75"))
        #expect(cardBalance.available?.amount == Decimal(string: "9884.15"))

        let cardTransactions = try await source.transactions(accountID: WalletSample.appleCardID)
        #expect(cardTransactions.count == 5)
        #expect(cardTransactions.map(\.transactionDate) == cardTransactions.map(\.transactionDate).sorted(by: >))

        #expect(try await source.currentBalance(forAccountID: UUID()) == nil)
        #expect(try await source.transactions(accountID: UUID()).isEmpty)
    }

    @Test func streamsMultiChunkTransactionHistoryAndResumesFromTokens() async throws {
        let source = FakeFinanceDataSource.sample()

        let all = try await collectChunks(
            from: source.transactionChangeChunks(accountID: WalletSample.appleCardID, since: nil))
        #expect(all.count == 2)
        #expect(all[0].inserted.count == 5)
        #expect(all[0].updated.isEmpty)
        #expect(all[0].deleted.isEmpty)
        #expect(all[1].inserted.count == 1)
        #expect(all[1].updated.map(\.status) == [.booked, .rejected])
        #expect(all[1].deleted.count == 1)
        #expect(all[0].newToken != all[1].newToken)

        let resumed = try await collectChunks(
            from: source.transactionChangeChunks(accountID: WalletSample.appleCardID, since: all[0].newToken)
        )
        #expect(resumed.count == 1)
        #expect(resumed[0].inserted.map(\.id) == all[1].inserted.map(\.id))
        #expect(resumed[0].newToken == all[1].newToken)

        let replayed = try await collectChunks(
            from: source.transactionChangeChunks(accountID: WalletSample.appleCardID, since: all[0].newToken)
        )
        #expect(replayed.count == 1)
        #expect(replayed[0].newToken == all[1].newToken)

        let caughtUp = try await collectChunks(
            from: source.transactionChangeChunks(accountID: WalletSample.appleCardID, since: all[1].newToken)
        )
        #expect(caughtUp.isEmpty)
    }

    @Test func treatsAnEmptyTokenAsTheStart() async throws {
        let source = FakeFinanceDataSource.sample()
        let chunks = try await collectChunks(
            from: source.transactionChangeChunks(accountID: WalletSample.savingsID, since: Data())
        )
        #expect(chunks.count == 1)
        #expect(chunks[0].inserted.count == 1)
    }

    @Test func rejectsCorruptOrForeignTokens() async throws {
        let source = FakeFinanceDataSource.sample()
        let cardChunks = try await collectChunks(
            from: source.transactionChangeChunks(accountID: WalletSample.appleCardID, since: nil)
        )

        await #expect(throws: FinanceDataError.invalidToken) {
            _ = try await collectChunks(
                from: source.transactionChangeChunks(
                    accountID: WalletSample.appleCardID, since: Data("not-a-token".utf8))
            )
        }
        await #expect(throws: FinanceDataError.invalidToken) {
            _ = try await collectChunks(
                from: source.transactionChangeChunks(
                    accountID: WalletSample.savingsID, since: cardChunks[0].newToken)
            )
        }
    }

    @Test func returnsNothingForAnAccountWithoutHistory() async throws {
        let source = FakeFinanceDataSource.sample()
        let chunks = try await collectChunks(from: source.transactionChangeChunks(accountID: UUID(), since: nil))
        #expect(chunks.isEmpty)
    }

    private func collectChunks(
        from stream: AsyncThrowingStream<WalletTransactionChunk, any Error>
    ) async throws -> [WalletTransactionChunk] {
        var collected: [WalletTransactionChunk] = []
        for try await chunk in stream {
            collected.append(chunk)
        }
        return collected
    }
}
