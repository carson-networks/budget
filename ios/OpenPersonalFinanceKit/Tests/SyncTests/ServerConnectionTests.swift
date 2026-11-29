import Domain
import Fakes
import Foundation
import Sync
import Testing

struct ServerConnectionTests {
    private func makeConnection(
        saved: ServerSettings? = nil,
        statusResult: Result<ServerStatus, BudgetAPIError> = .failure(.unimplemented)
    ) -> (connection: ServerConnection, store: InMemorySettingsStore, api: FakeBudgetAPI) {
        let store = InMemorySettingsStore(settings: saved)
        let api = FakeBudgetAPI(statusResult: statusResult)
        return (ServerConnection(store: store, api: api), store, api)
    }

    @Test func loadsAndSavesSettingsThroughStore() async throws {
        let (connection, store, _) = makeConnection()
        #expect(try await connection.settings() == nil)

        let endpoint = try #require(URL(string: "https://budget.example.com/api"))
        let settings = ServerSettings(endpoint: endpoint, apiKey: "test-api-key")
        try await connection.save(settings)

        #expect(try await store.load() == settings)
        #expect(try await connection.settings() == settings)
    }

    @Test func testConnectionReturnsConnectedOnSuccess() async throws {
        let status = ServerStatus(keyName: "Carson's iPhone", serverVersion: "0.27.0")
        let (connection, _, api) = makeConnection(statusResult: .success(status))
        let endpoint = try #require(URL(string: "https://budget.example.com/api"))

        let result = await connection.testConnection(endpoint: endpoint, apiKey: "my-key")

        #expect(result == .connected(status))
        #expect(await api.statusCalls == [FakeBudgetAPI.StatusCall(endpoint: endpoint, apiKey: "my-key")])
    }

    @Test(arguments: [
        (BudgetAPIError.unimplemented, ConnectionTestResult.unimplemented),
        (BudgetAPIError.unauthenticated, ConnectionTestResult.unauthenticated),
        (BudgetAPIError.failedPrecondition("blocked"), ConnectionTestResult.other("blocked")),
        (BudgetAPIError.unreachable("DNS lookup failed"), ConnectionTestResult.unreachable("DNS lookup failed")),
        (BudgetAPIError.other("internal error"), ConnectionTestResult.other("internal error")),
    ])
    func testConnectionMapsEveryBudgetAPIError(
        apiError: BudgetAPIError,
        expected: ConnectionTestResult
    ) async throws {
        let (connection, _, api) = makeConnection(statusResult: .failure(apiError))
        let endpoint = try #require(URL(string: "https://budget.example.com/api"))

        let result = await connection.testConnection(endpoint: endpoint, apiKey: "my-key")

        #expect(result == expected)
        #expect(await api.statusCalls.count == 1)
    }

    @Test func statusReturnsNilWhenUnconfigured() async throws {
        let (connection, _, api) = makeConnection(saved: nil)

        #expect(try await connection.status() == nil)
        #expect(await api.statusCalls.isEmpty)
    }

    @Test func statusReturnsServerStatusWhenConfigured() async throws {
        let endpoint = try #require(URL(string: "https://budget.example.com/api"))
        let saved = ServerSettings(endpoint: endpoint, apiKey: "my-key")
        let expected = ServerStatus(keyName: "Carson's iPhone", serverVersion: "0.27.0")
        let (connection, _, api) = makeConnection(saved: saved, statusResult: .success(expected))

        let status = try await connection.status()

        #expect(status == expected)
        #expect(await api.statusCalls == [FakeBudgetAPI.StatusCall(endpoint: endpoint, apiKey: "my-key")])
    }
}
