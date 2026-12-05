import Domain
import Fakes
import Features
import Foundation
import Testing

struct SettingsModelTests {
    @Test func loadsUnconfiguredStateWhenNothingIsSaved() async {
        let model = SettingsModel(
            settingsStore: InMemorySettingsStore(),
            api: FakeBudgetAPI(),
            allowLocalHTTP: true
        )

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
        let model = SettingsModel(
            settingsStore: InMemorySettingsStore(settings: saved),
            api: FakeBudgetAPI(),
            allowLocalHTTP: false
        )

        await model.load()

        #expect(model.isLoaded)
        #expect(model.isConfigured)
        #expect(model.endpointText == "https://budget.example.com/api")
        #expect(model.apiKeyText == "saved-key")
        #expect(!model.hasUnsavedChanges)
        #expect(model.missingAPISuffixHint == nil)
    }

    @Test func validatesURLAndShowsMissingAPISuffixHint() {
        let model = SettingsModel(
            settingsStore: InMemorySettingsStore(),
            api: FakeBudgetAPI(),
            allowLocalHTTP: false
        )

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
        let store = InMemorySettingsStore()
        let model = SettingsModel(
            settingsStore: store,
            api: FakeBudgetAPI(),
            allowLocalHTTP: true
        )

        model.updateEndpoint("  http://localhost:8080/api/  ")
        model.updateAPIKey("  my-secret-key  ")

        let saved = await model.save()

        #expect(saved)
        #expect(model.isConfigured)
        #expect(model.endpointText == "http://localhost:8080/api")
        #expect(model.apiKeyText == "my-secret-key")
        #expect(!model.hasUnsavedChanges)
        #expect(!model.saveFailed)

        let stored = try await store.load()
        #expect(stored?.endpoint.absoluteString == "http://localhost:8080/api")
        #expect(stored?.apiKey == "my-secret-key")
    }

    @Test func reportsSaveFailureWithoutMarkingConfigured() async {
        let store = InMemorySettingsStore(saveError: CocoaError(.fileWriteUnknown))
        let model = SettingsModel(
            settingsStore: store,
            api: FakeBudgetAPI(),
            allowLocalHTTP: true
        )

        model.updateEndpoint("https://budget.example.com/api")
        let saved = await model.save()

        #expect(!saved)
        #expect(!model.isConfigured)
        #expect(model.saveFailed)
    }

    @Test func testConnectionDisplaysUnimplementedMessage() async {
        let api = FakeBudgetAPI(statusResult: .failure(.unimplemented))
        let model = SettingsModel(
            settingsStore: InMemorySettingsStore(),
            api: api,
            allowLocalHTTP: true
        )
        model.updateEndpoint("http://localhost:8080/api/")
        model.updateAPIKey("key-123")

        await model.testConnection()

        #expect(model.testResult == .unimplemented)
        #expect(model.testResultTone == .info)
        #expect(model.testResultMessage == "Reached budget-server (not yet enabled)")
        let calls = await api.statusCalls
        #expect(calls.count == 1)
        #expect(calls.first?.endpoint.absoluteString == "http://localhost:8080/api")
        #expect(calls.first?.apiKey == "key-123")
    }

    @Test func testConnectionDisplaysUnreachableReason() async {
        let api = FakeBudgetAPI(statusResult: .failure(.unreachable("The request timed out.")))
        let model = SettingsModel(
            settingsStore: InMemorySettingsStore(),
            api: api,
            allowLocalHTTP: false
        )
        model.updateEndpoint("https://budget.example.com/api")

        await model.testConnection()

        #expect(model.testResult == .unreachable("The request timed out."))
        #expect(model.testResultTone == .failure)
        #expect(model.testResultMessage?.contains("The request timed out.") == true)
    }

    @Test func testConnectionDisplaysUnauthenticatedAndConnectedResults() async {
        let api = FakeBudgetAPI(statusResult: .failure(.unauthenticated))
        let model = SettingsModel(
            settingsStore: InMemorySettingsStore(),
            api: api,
            allowLocalHTTP: false
        )
        model.updateEndpoint("https://budget.example.com/api")

        await model.testConnection()
        #expect(model.testResultTone == .failure)
        #expect(model.testResultMessage == "API key was rejected.")

        let status = ServerStatus(keyName: "Carson's iPhone", serverVersion: "0.27.0")
        await api.setStatusResult(.success(status))
        await model.testConnection()
        #expect(model.testResultTone == .success)
        #expect(model.testResultMessage?.contains("Carson's iPhone") == true)
    }

    @Test func testConnectionDoesNotCallServerWhenURLIsInvalid() async {
        let api = FakeBudgetAPI()
        let model = SettingsModel(
            settingsStore: InMemorySettingsStore(),
            api: api,
            allowLocalHTTP: false
        )
        model.updateEndpoint("http://localhost:8080/api")

        await model.testConnection()

        #expect(model.validationError == .httpsRequired)
        #expect(model.testResult == nil)
        #expect(await api.statusCalls.isEmpty)
    }

    @Test func editingInputsClearsStaleTestResult() async {
        let api = FakeBudgetAPI(statusResult: .failure(.unimplemented))
        let model = SettingsModel(
            settingsStore: InMemorySettingsStore(),
            api: api,
            allowLocalHTTP: true
        )
        model.updateEndpoint("http://localhost:8080/api")

        await model.testConnection()
        #expect(model.testResult == .unimplemented)

        model.updateEndpoint("http://localhost:8080/other")
        #expect(model.testResult == nil)
    }

    @Test func refreshesKeyNameFromSavedSettingsWithoutBlockingLoad() async throws {
        let endpoint = try #require(URL(string: "https://budget.example.com/api"))
        let store = InMemorySettingsStore(settings: ServerSettings(endpoint: endpoint, apiKey: "saved-key"))
        let api = FakeBudgetAPI(statusResult: .success(ServerStatus(keyName: "My iPhone", serverVersion: "0.26.0")))
        let model = SettingsModel(settingsStore: store, api: api, allowLocalHTTP: false)

        await model.load()
        #expect(model.isLoaded)
        #expect(model.connectedKeyName == nil)
        #expect(await api.statusCalls.isEmpty)

        await model.refreshKeyName()
        #expect(model.connectedKeyName == "My iPhone")

        await api.setStatusResult(.failure(.unauthenticated))
        await model.refreshKeyName()
        #expect(model.connectedKeyName == nil)
    }
}
