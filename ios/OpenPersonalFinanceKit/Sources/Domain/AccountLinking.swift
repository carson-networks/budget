import Foundation

public struct LinkedAccountsSnapshot: Equatable, Sendable {
    public let serverAccounts: [BudgetAccount]
    public let trackedAccountIDs: Set<UUID>

    public init(serverAccounts: [BudgetAccount], trackedAccountIDs: Set<UUID> = []) {
        self.serverAccounts = serverAccounts
        self.trackedAccountIDs = trackedAccountIDs
    }
}

public protocol AccountLinking: Sendable {
    func loadAccounts() async throws -> LinkedAccountsSnapshot
    @discardableResult
    func linkAccount(_ link: AccountLink) async throws -> String
    func unlinkAccount(financeKitAccountID: UUID) async throws
}
