import Domain
import Foundation
import os

package struct AccountLinker: AccountLinking {
    private let settings: any SettingsStoring
    private let api: any BudgetAPI
    private let tokens: any TokenStoring

    package init(
        settings: any SettingsStoring,
        api: any BudgetAPI,
        tokens: any TokenStoring
    ) {
        self.settings = settings
        self.api = api
        self.tokens = tokens
    }

    package func loadAccounts() async throws -> LinkedAccountsSnapshot {
        let serverSettings = try await requireSettings()
        let serverAccounts = try await mapAPIErrors {
            try await api.listAccounts(endpoint: serverSettings.endpoint, apiKey: serverSettings.apiKey)
        }
        let trackedIDs = try await Set(tokens.accountIDs())
        Log.logger.info(
            "Loaded \(serverAccounts.count, privacy: .public) server accounts and \(trackedIDs.count, privacy: .public) tracked local accounts"
        )
        return LinkedAccountsSnapshot(
            serverAccounts: serverAccounts,
            trackedAccountIDs: trackedIDs
        )
    }

    @discardableResult
    package func linkAccount(_ link: AccountLink) async throws -> String {
        let serverSettings = try await requireSettings()
        let accountID = try await mapAPIErrors {
            try await api.linkAccount(
                endpoint: serverSettings.endpoint,
                apiKey: serverSettings.apiKey,
                link: link
            )
        }
        Log.logger.info(
            "Linked wallet account \(link.financeKitAccountID.uuidString, privacy: .public) to \(accountID, privacy: .public)"
        )
        return accountID
    }

    package func unlinkAccount(financeKitAccountID: UUID) async throws {
        let serverSettings = try await requireSettings()
        try await mapAPIErrors {
            try await api.unlinkAccount(
                endpoint: serverSettings.endpoint,
                apiKey: serverSettings.apiKey,
                financeKitAccountID: financeKitAccountID
            )
        }
        try await tokens.remove(for: financeKitAccountID)
        Log.logger.info("Unlinked wallet account \(financeKitAccountID.uuidString, privacy: .public)")
    }

    private func requireSettings() async throws -> ServerSettings {
        guard let loaded = try await settings.load() else {
            throw AccountLinkingError.notConfigured
        }
        return loaded
    }

    private func mapAPIErrors<T>(_ operation: () async throws -> T) async throws -> T {
        do {
            return try await operation()
        } catch let error as BudgetAPIError {
            throw AccountLinkingError(apiError: error)
        }
    }
}

extension AccountLinkingError {
    fileprivate init(apiError: BudgetAPIError) {
        switch apiError {
        case .unauthenticated:
            self = .unauthenticated
        case .unimplemented:
            self = .unimplemented
        case .failedPrecondition(let message):
            self = .failedPrecondition(message)
        case .unreachable(let reason):
            self = .unreachable(reason)
        case .other(let message):
            self = .other(message)
        }
    }
}
