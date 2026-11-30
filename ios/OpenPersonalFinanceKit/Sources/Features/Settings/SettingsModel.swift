import Domain
import Foundation
import Observation
import os

@Observable
public final class SettingsModel {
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
    public private(set) var testResult: ConnectionTestResult?
    public private(set) var keyName: String?
    public private(set) var loadFailed = false
    public private(set) var saveFailed = false

    private var savedSettings: ServerSettings?
    private let connection: any ServerConnecting
    private let allowLocalHTTP: Bool

    public init(
        connection: any ServerConnecting,
        allowLocalHTTP: Bool = EndpointURL.allowsLocalHTTPByDefault
    ) {
        self.connection = connection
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
            let loaded = try await connection.settings()
            savedSettings = loaded
            isConfigured = loaded != nil
            if let loaded {
                endpointText = loaded.endpoint.absoluteString
                apiKeyText = loaded.apiKey
                validateCurrentInput()
            } else {
                keyName = nil
            }
            loadFailed = false
        } catch {
            Log.logger.error("Loading server settings failed: \(String(describing: error), privacy: .public)")
            loadFailed = true
        }
        isLoaded = true
        // After isLoaded: an unreachable server must not hold the app on its launch spinner.
        if savedSettings != nil { await refreshKeyName() }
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
                try await connection.save(updated)
                savedSettings = updated
                endpointText = validated.url.absoluteString
                apiKeyText = trimmedKey
                validationError = nil
                showMissingAPISuffixHint = validated.missingAPISuffix
                isConfigured = true
                saveFailed = false
                keyName = nil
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
            let result = await connection.testConnection(endpoint: validated.url, apiKey: trimmedKey)
            testResult = result
            if case .connected(let status) = result, !status.keyName.isEmpty {
                keyName = status.keyName
            }
        }
    }

    private func refreshKeyName() async {
        do {
            if let status = try await connection.status(), !status.keyName.isEmpty {
                keyName = status.keyName
            }
        } catch {
            // Best-effort lookup; Settings still loads when offline or before server P4-S1 is deployed.
            Log.logger.debug("Fetching server status failed: \(String(describing: error), privacy: .public)")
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
