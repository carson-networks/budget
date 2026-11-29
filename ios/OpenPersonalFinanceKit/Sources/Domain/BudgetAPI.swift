import Foundation

public protocol BudgetAPI: Sendable {
    func getStatus(endpoint: URL, apiKey: String) async throws -> ServerStatus
}
