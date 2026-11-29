import Foundation

public protocol BudgetAPI: Sendable {
    func getStatus(endpoint: URL, apiKey: String) async throws -> ServerStatus
    func listAccounts(endpoint: URL, apiKey: String) async throws -> [BudgetAccount]
    @discardableResult
    func linkAccount(endpoint: URL, apiKey: String, link: AccountLink) async throws -> String
    func unlinkAccount(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws
}
