import Foundation

public protocol ServerConnecting: Sendable {
    func settings() async throws -> ServerSettings?
    func save(_ settings: ServerSettings) async throws
    func testConnection(endpoint: URL, apiKey: String) async -> ConnectionTestResult
}
