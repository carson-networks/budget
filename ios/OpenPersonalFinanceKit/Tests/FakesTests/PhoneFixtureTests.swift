import Domain
import Fakes
import Foundation
import Testing

struct PhoneFixtureTests {
    @Test(arguments: [
        "apple-card",
        "apple-card-second-phone",
        "apple-cash",
        "savings",
    ])
    func loadsBundledPhoneFixture(name: String) async throws {
        let fixture = try FixtureFiles.load(named: name, subdirectory: "Fixtures/Phone")
        let source = FakeFinanceDataSource(fixture: fixture)

        let accounts = try await source.accountChanges(since: nil)
        #expect(accounts.inserted.count == 1)

        let account = try #require(accounts.inserted.first)
        let balances = try await source.balanceChanges(accountID: account.id, since: nil)
        #expect(!balances.inserted.isEmpty)

        let transactions = try await source.transactionChanges(accountID: account.id, since: nil)
        #expect(!transactions.inserted.isEmpty)
    }

    @Test func appleCardFixtureReflectsRealDeviceBehaviour() async throws {
        let fixture = try FixtureFiles.load(named: "apple-card", subdirectory: "Fixtures/Phone")
        let source = FakeFinanceDataSource(fixture: fixture)

        let account = try #require(try await source.accountChanges(since: nil).inserted.first)
        #expect(account.kind == .liability)
        #expect(account.creditLimit != nil)

        let balance = try #require(try await source.balanceChanges(accountID: account.id, since: nil).inserted.first)
        #expect(balance.booked?.creditDebitIndicator == .debit)
        #expect(balance.available?.creditDebitIndicator == .debit)

        let step0 = try await source.transactionChanges(accountID: account.id, since: nil)
        let pendingIDs = Set(step0.inserted.filter { $0.status == .pending }.map(\.id))
        #expect(!pendingIDs.isEmpty)
        #expect(!step0.deleted.isEmpty)

        let step1 = try await source.transactionChanges(accountID: account.id, since: step0.newToken)
        let settled = step1.updated.filter { $0.status == .booked && pendingIDs.contains($0.id) }
        #expect(settled.count == 1)
        #expect(settled.first?.postedDate != nil)
    }

    @Test func sharedAccountIDsDifferAcrossPhones() async throws {
        let phone1 = try FixtureFiles.load(named: "apple-card-second-phone", subdirectory: "Fixtures/Phone")
        let phone2 = try FixtureFiles.load(named: "apple-card", subdirectory: "Fixtures/Phone")

        let source1 = FakeFinanceDataSource(fixture: phone1)
        let source2 = FakeFinanceDataSource(fixture: phone2)

        let account1 = try #require(try await source1.accountChanges(since: nil).inserted.first)
        let account2 = try #require(try await source2.accountChanges(since: nil).inserted.first)
        #expect(account1.id != account2.id)

        let txs1 = try await source1.transactionChanges(accountID: account1.id, since: nil).inserted
        let txs2 = try await source2.transactionChanges(accountID: account2.id, since: nil).inserted
        #expect(Set(txs1.map(\.id)).isDisjoint(with: Set(txs2.map(\.id))))
    }
}
