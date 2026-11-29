import Domain
import Foundation
import os

package struct ServerConnection: ServerConnecting {
    private let store: any SettingsStoring
    private let api: any BudgetAPI

    package init(store: any SettingsStoring, api: any BudgetAPI) {
        self.store = store
        self.api = api
    }

    package func settings() async throws -> ServerSettings? {
        try await store.load()
    }

    package func save(_ settings: ServerSettings) async throws {
        try await store.save(settings)
        Log.logger.info("Saved server endpoint \(settings.endpoint.host() ?? "unknown", privacy: .public)")
    }

    package func status() async throws -> ServerStatus? {
        guard let saved = try await store.load() else { return nil }
        return try await api.getStatus(endpoint: saved.endpoint, apiKey: saved.apiKey)
    }

    package func testConnection(endpoint: URL, apiKey: String) async -> ConnectionTestResult {
        do {
            let status = try await api.getStatus(endpoint: endpoint, apiKey: apiKey)
            Log.logger.info("Connection test succeeded (server \(status.serverVersion, privacy: .public))")
            return .connected(status)
        } catch let error as BudgetAPIError {
            return mapError(error)
        } catch {
            Log.logger.error("Connection test failed: \(String(describing: error), privacy: .public)")
            return .other(error.localizedDescription)
        }
    }

    private func mapError(_ error: BudgetAPIError) -> ConnectionTestResult {
        switch error {
        case .unimplemented:
            Log.logger.info("Connection test reached server (unimplemented)")
            return .unimplemented
        case .unauthenticated:
            Log.logger.warning("Connection test rejected API key")
            return .unauthenticated
        case .failedPrecondition(let message):
            Log.logger.warning("Connection test precondition failed: \(message, privacy: .public)")
            return .other(message)
        case .unreachable(let reason):
            Log.logger.warning("Connection test unreachable: \(reason, privacy: .public)")
            return .unreachable(reason)
        case .other(let message):
            Log.logger.error("Connection test failed: \(message, privacy: .public)")
            return .other(message)
        }
    }
}
