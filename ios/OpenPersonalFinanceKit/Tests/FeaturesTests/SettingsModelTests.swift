import Domain
import Fakes
import Features
import Foundation
import Testing

struct SettingsModelTests {
    @Test func loadsUnconfiguredStateWhenNothingIsSaved() async {
        let connection = FakeServerConnection()
        let model = SettingsModel(connection: connection, allowLocalHTTP: true)

        await model.load()

        #expect(model.isLoaded)
        #expect(!model.isConfigured)
        #expect(!model.loadFailed)
        #expect(model.endpointText.isEmpty)
        #expect(model.apiKeyText.isEmpty)
    }

    @Test func loadsSavedSettings() async throws {
        let endpoint = try #require(URL(string: "https://budget.example.com/api"))
        let saved = ServerSettings(endpoint: endpoint, apiKey: "saved-key")
        let connection = FakeServerConnection(settings: saved)
        let model = SettingsModel(connection: connection, allowLocalHTTP: false)

        await model.load()

        #expect(model.isLoaded)
        #expect(model.isConfigured)
        #expect(model.endpointText == "https://budget.example.com/api")
        #expect(model.apiKeyText == "saved-key")
        #expect(!model.hasUnsavedChanges)
        #expect(model.missingAPISuffixHint == nil)
    }

    @Test func validatesURLAndShowsMissingAPISuffixHint() {
        let model = SettingsModel(connection: FakeServerConnection(), allowLocalHTTP: false)

        model.updateEndpoint("http://budget.example.com/api")
        #expect(model.validationError == .httpsRequired)
        #expect(model.validationMessage != nil)
        #expect(!model.canTest)
        #expect(!model.canSave)

        model.updateEndpoint("https://budget.example.com")
        #expect(model.validationError == nil)
        #expect(model.showMissingAPISuffixHint)
        #expect(model.missingAPISuffixHint != nil)
        #expect(model.canTest)
        #expect(model.canSave)

        model.updateEndpoint("https://budget.example.com/api/")
        #expect(model.validationError == nil)
        #expect(!model.showMissingAPISuffixHint)
    }

    @Test func savesNormalizedEndpointAndTrimmedKey() async throws {
        let connection = FakeServerConnection()
        let model = SettingsModel(connection: connection, allowLocalHTTP: true)

        model.updateEndpoint("  http://localhost:8080/api/  ")
        model.updateAPIKey("  my-secret-key  ")

        let saved = await model.save()

        #expect(saved)
        #expect(model.isConfigured)
        #expect(model.endpointText == "http://localhost:8080/api")
        #expect(model.apiKeyText == "my-secret-key")
        #expect(!model.hasUnsavedChanges)
        #expect(!model.saveFailed)

        let stored = try await connection.settings()
        #expect(stored?.endpoint.absoluteString == "http://localhost:8080/api")
        #expect(stored?.apiKey == "my-secret-key")
    }

    @Test func reportsSaveFailureWithoutMarkingConfigured() async {
        let connection = FakeServerConnection()
        await connection.setSaveError(CocoaError(.fileWriteUnknown))
        let model = SettingsModel(connection: connection, allowLocalHTTP: true)

        model.updateEndpoint("https://budget.example.com/api")
        let saved = await model.save()

        #expect(!saved)
        #expect(!model.isConfigured)
        #expect(model.saveFailed)
    }

    @Test func testConnectionDisplaysUnimplementedMessage() async {
        let connection = FakeServerConnection(testResult: .unimplemented)
        let model = SettingsModel(connection: connection, allowLocalHTTP: true)
        model.updateEndpoint("http://localhost:8080/api/")
        model.updateAPIKey("key-123")

        await model.testConnection()

        #expect(model.testResult == .unimplemented)
        #expect(model.testResultTone == .info)
        #expect(model.testResultMessage == "Reached budget-server (not yet enabled)")
        let calls = await connection.testCalls
        #expect(calls.count == 1)
        #expect(calls.first?.endpoint.absoluteString == "http://localhost:8080/api")
        #expect(calls.first?.apiKey == "key-123")
    }

    @Test func testConnectionDisplaysUnreachableReason() async {
        let connection = FakeServerConnection(testResult: .unreachable("The request timed out."))
        let model = SettingsModel(connection: connection, allowLocalHTTP: false)
        model.updateEndpoint("https://budget.example.com/api")

        await model.testConnection()

        #expect(model.testResult == .unreachable("The request timed out."))
        #expect(model.testResultTone == .failure)
        #expect(model.testResultMessage?.contains("The request timed out.") == true)
    }

    @Test func testConnectionDisplaysUnauthenticatedAndConnectedResults() async {
        let connection = FakeServerConnection(testResult: .unauthenticated)
        let model = SettingsModel(connection: connection, allowLocalHTTP: false)
        model.updateEndpoint("https://budget.example.com/api")

        await model.testConnection()
        #expect(model.testResultTone == .failure)
        #expect(model.testResultMessage == "API key was rejected.")

        let status = ServerStatus(keyName: "Carson's iPhone", serverVersion: "0.27.0")
        await connection.setTestResult(.connected(status))
        await model.testConnection()
        #expect(model.testResultTone == .success)
        #expect(model.testResultMessage?.contains("Carson's iPhone") == true)
    }

    @Test func testConnectionDoesNotCallServerWhenURLIsInvalid() async {
        let connection = FakeServerConnection()
        let model = SettingsModel(connection: connection, allowLocalHTTP: false)
        model.updateEndpoint("http://localhost:8080/api")

        await model.testConnection()

        #expect(model.validationError == .httpsRequired)
        #expect(model.testResult == nil)
        #expect(await connection.testCalls.isEmpty)
    }

    @Test func editingInputsClearsStaleTestResult() async {
        let connection = FakeServerConnection(testResult: .unimplemented)
        let model = SettingsModel(connection: connection, allowLocalHTTP: true)
        model.updateEndpoint("http://localhost:8080/api")

        await model.testConnection()
        #expect(model.testResult == .unimplemented)

        model.updateEndpoint("http://localhost:8080/other")
        #expect(model.testResult == nil)
    }

    @Test func loadPopulatesKeyNameFromServerStatus() async throws {
        let endpoint = try #require(URL(string: "https://budget.example.com/api"))
        let saved = ServerSettings(endpoint: endpoint, apiKey: "secret")
        let connection = FakeServerConnection(
            settings: saved,
            statusResult: .success(ServerStatus(keyName: "Carson's iPhone", serverVersion: "0.27.0"))
        )
        let model = SettingsModel(connection: connection)

        await model.load()

        #expect(model.isConfigured)
        #expect(!model.loadFailed)
        #expect(model.keyName == "Carson's iPhone")
    }

    @Test func loadFinishesBeforeTheKeyNameLookup() async throws {
        let endpoint = try #require(URL(string: "https://budget.example.com/api"))
        let saved = ServerSettings(endpoint: endpoint, apiKey: "secret")
        let connection = FakeServerConnection(
            settings: saved,
            statusResult: .success(ServerStatus(keyName: "Carson's iPhone", serverVersion: "0.27.0"))
        )
        let (entered, release) = await connection.holdStatus()
        let model = SettingsModel(connection: connection)

        let loading = Task { await model.load() }
        for await _ in entered { break }

        #expect(model.isLoaded)
        #expect(model.isConfigured)
        #expect(model.keyName == nil)

        release.finish()
        await loading.value
        #expect(model.keyName == "Carson's iPhone")
    }

    @Test func loadStillSucceedsWhenStatusLookupFails() async throws {
        let endpoint = try #require(URL(string: "https://budget.example.com/api"))
        let saved = ServerSettings(endpoint: endpoint, apiKey: "secret")
        let connection = FakeServerConnection(
            settings: saved,
            statusResult: .failure(BudgetAPIError.unreachable("offline"))
        )
        let model = SettingsModel(connection: connection)

        await model.load()

        #expect(model.isConfigured)
        #expect(!model.loadFailed)
        #expect(model.keyName == nil)
    }

    @Test func testConnectionUpdatesKeyNameOnConnected() async {
        let status = ServerStatus(keyName: "Work iPhone", serverVersion: "0.27.0")
        let connection = FakeServerConnection(testResult: .connected(status))
        let model = SettingsModel(connection: connection)
        model.updateEndpoint("https://budget.example.com/api")

        await model.testConnection()

        #expect(model.keyName == "Work iPhone")
    }
}
