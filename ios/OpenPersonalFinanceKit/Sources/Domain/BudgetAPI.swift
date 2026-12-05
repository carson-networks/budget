import Foundation

public protocol BudgetAPI: Sendable {
    func getStatus(endpoint: URL, apiKey: String) async throws -> ServerStatus
    func listAccounts(endpoint: URL, apiKey: String) async throws -> [BudgetAccount]
    func linkAccount(endpoint: URL, apiKey: String, link: AccountLink) async throws -> UUID
    func unlinkAccount(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws
    func pushChanges(endpoint: URL, apiKey: String, request: PushChangesRequest) async throws -> PushChangesResult
    func resetAccountSync(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws -> Int64
}
