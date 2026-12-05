import Domain
import Foundation
import Observation
import os

@Observable
public final class SettingsModel {
    public enum TestResult: Equatable, Sendable {
        case connected(ServerStatus)
        case unimplemented
        case unauthenticated
        case unreachable(String)
        case other(String)
    }

    public enum TestResultTone: Equatable, Sendable {
        case success
        case info
        case failure
    }

    public private(set) var isLoaded = false
    public private(set) var isConfigured = false
    public private(set) var endpointText = ""
    public private(set) var apiKeyText = ""
    public private(set) var validationError: EndpointValidationError?
    public private(set) var showMissingAPISuffixHint = false
    public private(set) var isSaving = false
    public private(set) var isTesting = false
    public private(set) var testResult: TestResult?
    public private(set) var connectedKeyName: String?
    public private(set) var loadFailed = false
    public private(set) var saveFailed = false

    private var savedSettings: ServerSettings?
    private let settingsStore: any SettingsStoring
    private let api: any BudgetAPI
    private let allowLocalHTTP: Bool

    public init(
        settingsStore: any SettingsStoring,
        api: any BudgetAPI,
        allowLocalHTTP: Bool = EndpointURL.allowsLocalHTTPByDefault
    ) {
        self.settingsStore = settingsStore
        self.api = api
        self.allowLocalHTTP = allowLocalHTTP
    }

    public var hasUnsavedChanges: Bool {
        let trimmedEndpoint = endpointText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKeyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let savedSettings else {
            return !trimmedEndpoint.isEmpty || !trimmedKey.isEmpty
        }
        let normalizedEndpoint: String =
            if case .success(let validated) = EndpointURL.validate(
                endpointText, allowLocalHTTP: allowLocalHTTP)
            {
                validated.url.absoluteString
            } else {
                trimmedEndpoint
            }
        return normalizedEndpoint != savedSettings.endpoint.absoluteString
            || trimmedKey != savedSettings.apiKey
    }

    public var canSave: Bool {
        !isSaving
            && validationError == nil
            && !endpointText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var canTest: Bool {
        !isTesting
            && validationError == nil
            && !endpointText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var validationMessage: String? {
        switch validationError {
        case nil:
            nil
        case .empty:
            "Enter your budget-server URL."
        case .invalidURL:
            "Enter a valid URL, for example https://budget.example.com/api."
        case .httpsRequired:
            allowLocalHTTP
                ? "Endpoint URL must use https (or http for local addresses in debug builds)."
                : "Endpoint URL must use https."
        }
    }

    public var missingAPISuffixHint: String? {
        showMissingAPISuffixHint ? "Most deployments serve the API under /api." : nil
    }

    public var testResultTone: TestResultTone? {
        switch testResult {
        case nil: nil
        case .connected: .success
        case .unimplemented: .info
        case .unauthenticated, .unreachable, .other: .failure
        }
    }

    public var testResultMessage: String? {
        switch testResult {
        case nil:
            return nil
        case .connected(let status):
            if !status.keyName.isEmpty, !status.serverVersion.isEmpty {
                return "Connected to budget-server \(status.serverVersion) as \(status.keyName)."
            }
            if !status.keyName.isEmpty {
                return "Connected as \(status.keyName)."
            }
            return "Connected to budget-server."
        case .unimplemented:
            return "Reached budget-server (not yet enabled)"
        case .unauthenticated:
            return "API key was rejected."
        case .unreachable(let reason):
            return reason.isEmpty ? "Couldn't reach server." : "Couldn't reach server: \(reason)"
        case .other(let message):
            return message.isEmpty ? "Connection failed." : "Connection failed: \(message)"
        }
    }

    public func load() async {
        do {
            let loaded = try await settingsStore.load()
            savedSettings = loaded
            isConfigured = loaded != nil
            if let loaded {
                endpointText = loaded.endpoint.absoluteString
                apiKeyText = loaded.apiKey
                validateCurrentInput()
            }
            loadFailed = false
        } catch {
            Log.logger.error("Loading server settings failed: \(String(describing: error), privacy: .public)")
            loadFailed = true
        }
        isLoaded = true
    }

    public func refreshKeyName() async {
        guard let savedSettings else {
            connectedKeyName = nil
            return
        }
        do {
            let status = try await api.getStatus(endpoint: savedSettings.endpoint, apiKey: savedSettings.apiKey)
            connectedKeyName = status.keyName.isEmpty ? nil : status.keyName
        } catch BudgetAPIError.unauthenticated {
            connectedKeyName = nil
        } catch {
            Log.logger.warning("Refreshing API key name failed: \(String(describing: error), privacy: .public)")
        }
    }

    public func updateEndpoint(_ value: String) {
        guard value != endpointText else { return }
        endpointText = value
        saveFailed = false
        testResult = nil
        validateCurrentInput()
    }

    public func updateAPIKey(_ value: String) {
        guard value != apiKeyText else { return }
        apiKeyText = value
        saveFailed = false
        testResult = nil
    }

    @discardableResult
    public func save() async -> Bool {
        guard !isSaving else { return false }
        switch EndpointURL.validate(endpointText, allowLocalHTTP: allowLocalHTTP) {
        case .failure(let error):
            validationError = error
            showMissingAPISuffixHint = false
            return false
        case .success(let validated):
            isSaving = true
            defer { isSaving = false }
            let trimmedKey = apiKeyText.trimmingCharacters(in: .whitespacesAndNewlines)
            let updated = ServerSettings(endpoint: validated.url, apiKey: trimmedKey)
            do {
                try await settingsStore.save(updated)
                if savedSettings != updated {
                    connectedKeyName = nil
                }
                savedSettings = updated
                endpointText = validated.url.absoluteString
                apiKeyText = trimmedKey
                validationError = nil
                showMissingAPISuffixHint = validated.missingAPISuffix
                isConfigured = true
                saveFailed = false
                Log.logger.info(
                    "Saved server endpoint \(updated.endpoint.host() ?? "unknown", privacy: .public)"
                )
                await refreshKeyName()
                return true
            } catch {
                Log.logger.error("Saving server settings failed: \(String(describing: error), privacy: .public)")
                saveFailed = true
                return false
            }
        }
    }

    public func testConnection() async {
        guard !isTesting else { return }
        switch EndpointURL.validate(endpointText, allowLocalHTTP: allowLocalHTTP) {
        case .failure(let error):
            validationError = error
            showMissingAPISuffixHint = false
            testResult = nil
        case .success(let validated):
            isTesting = true
            defer { isTesting = false }
            validationError = nil
            showMissingAPISuffixHint = validated.missingAPISuffix
            let trimmedKey = apiKeyText.trimmingCharacters(in: .whitespacesAndNewlines)
            testResult = await performTestConnection(endpoint: validated.url, apiKey: trimmedKey)
        }
    }

    private func performTestConnection(endpoint: URL, apiKey: String) async -> TestResult {
        do {
            let status = try await api.getStatus(endpoint: endpoint, apiKey: apiKey)
            Log.logger.info("Connection test succeeded (server \(status.serverVersion, privacy: .public))")
            connectedKeyName = status.keyName.isEmpty ? nil : status.keyName
            return .connected(status)
        } catch let error as BudgetAPIError {
            return mapAPIError(error)
        } catch {
            Log.logger.error("Connection test failed: \(String(describing: error), privacy: .public)")
            return .other(error.localizedDescription)
        }
    }

    private func mapAPIError(_ error: BudgetAPIError) -> TestResult {
        switch error {
        case .unimplemented:
            Log.logger.info("Connection test reached server (unimplemented)")
            return .unimplemented
        case .unauthenticated:
            Log.logger.warning("Connection test rejected API key")
            return .unauthenticated
        case .notFound:
            Log.logger.warning("Connection test returned not found")
            return .other("Not found.")
        case .failedPrecondition:
            Log.logger.warning("Connection test returned failed precondition")
            return .other("Failed precondition.")
        case .aborted:
            Log.logger.warning("Connection test returned aborted")
            return .other("Aborted.")
        case .invalidArgument:
            Log.logger.warning("Connection test returned invalid argument")
            return .other("Invalid argument.")
        case .unreachable(let reason):
            Log.logger.warning("Connection test unreachable: \(reason, privacy: .public)")
            return .unreachable(reason)
        case .other(let message):
            Log.logger.error("Connection test failed: \(message, privacy: .public)")
            return .other(message)
        }
    }

    private func validateCurrentInput() {
        let trimmed = endpointText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            validationError = nil
            showMissingAPISuffixHint = false
            return
        }
        switch EndpointURL.validate(endpointText, allowLocalHTTP: allowLocalHTTP) {
        case .success(let validated):
            validationError = nil
            showMissingAPISuffixHint = validated.missingAPISuffix
        case .failure(let error):
            validationError = error
            showMissingAPISuffixHint = false
        }
    }
}
