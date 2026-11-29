import Domain
import Foundation
import Observation
import os

@Observable
public final class AccountsModel {
    public private(set) var rows: [AccountRow] = []
    public private(set) var isLoading = false
    public private(set) var isSubmitting = false
    public private(set) var loadError: String?
    public private(set) var actionError: String?

    private var walletAccounts: [WalletAccount] = []
    private var serverAccounts: [BudgetAccount] = []
    private let source: any FinanceDataSource
    private let linking: any AccountLinking

    public init(source: any FinanceDataSource, linking: any AccountLinking) {
        self.source = source
        self.linking = linking
    }

    public func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            async let loadedChanges = source.accountChanges(since: nil)
            async let loadedSnapshot = linking.loadAccounts()
            let (changes, snapshot) = try await (loadedChanges, loadedSnapshot)
            let wallet = changes.inserted + changes.updated
            walletAccounts = wallet
            serverAccounts = snapshot.serverAccounts
            rows = AccountJoin.rows(
                walletAccounts: wallet,
                serverAccounts: snapshot.serverAccounts,
                trackedAccountIDs: snapshot.trackedAccountIDs
            )
            loadError = nil
        } catch let error as FinanceDataError {
            Log.logger.warning("Loading Wallet accounts failed: \(String(describing: error), privacy: .public)")
            loadError = Self.financeErrorMessage(error)
        } catch let error as AccountLinkingError {
            Log.logger.warning("Loading server accounts failed: \(String(describing: error), privacy: .public)")
            loadError = Self.linkingErrorMessage(error)
        } catch {
            Log.logger.error("Loading accounts failed: \(String(describing: error), privacy: .public)")
            loadError = error.localizedDescription
        }
    }

    public func takeOverCandidates(for row: AccountRow) -> [WalletAccount] {
        AccountJoin.takeOverCandidates(
            for: row,
            walletAccounts: walletAccounts,
            serverAccounts: serverAccounts
        )
    }

    @discardableResult
    public func addNewAccount(
        walletAccount: WalletAccount,
        name: String,
        assetSubType: BudgetAccountSubType? = nil
    ) async -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? walletAccount.displayName : trimmedName
        let subType: BudgetAccountSubType =
            switch walletAccount.kind {
            case .liability:
                .appleCard
            case .asset:
                assetSubType
                    ?? BudgetAccountSubType.defaultAssetSubType(forDisplayName: walletAccount.displayName)
            }
        let link = AccountLink(
            financeKitAccountID: walletAccount.id,
            target: .new(
                AccountLink.NewAccount(
                    name: resolvedName,
                    type: walletAccount.kind.budgetAccountType,
                    subType: subType,
                    currencyCode: walletAccount.currencyCode,
                    institutionName: walletAccount.institutionName
                )
            )
        )
        return await performAction {
            try await linking.linkAccount(link)
        }
    }

    @discardableResult
    public func linkToExistingAccount(
        walletAccount: WalletAccount,
        existingAccountID: String
    ) async -> Bool {
        let link = AccountLink(
            financeKitAccountID: walletAccount.id,
            target: .existing(accountID: existingAccountID),
            takeOver: true
        )
        return await performAction {
            try await linking.linkAccount(link)
        }
    }

    @discardableResult
    public func takeOver(walletAccountID: UUID, existingAccountID: String) async -> Bool {
        let link = AccountLink(
            financeKitAccountID: walletAccountID,
            target: .existing(accountID: existingAccountID),
            takeOver: true
        )
        return await performAction {
            try await linking.linkAccount(link)
        }
    }

    @discardableResult
    public func stopSyncing(financeKitAccountID: UUID) async -> Bool {
        await performAction {
            try await linking.unlinkAccount(financeKitAccountID: financeKitAccountID)
        }
    }

    public func clearActionError() {
        actionError = nil
    }

    private func performAction(_ operation: () async throws -> Void) async -> Bool {
        guard !isSubmitting else { return false }
        isSubmitting = true
        actionError = nil
        do {
            try await operation()
            isSubmitting = false
            await load()
            return true
        } catch let error as AccountLinkingError {
            isSubmitting = false
            Log.logger.warning("Account action failed: \(String(describing: error), privacy: .public)")
            actionError = Self.linkingErrorMessage(error)
            return false
        } catch {
            isSubmitting = false
            Log.logger.error("Account action failed: \(String(describing: error), privacy: .public)")
            actionError = error.localizedDescription
            return false
        }
    }

    private static func financeErrorMessage(_ error: FinanceDataError) -> String {
        switch error {
        case .notAuthorized:
            "Wallet access is off. Allow access in Settings to view your accounts."
        case .dataUnavailable:
            "Wallet data is unavailable while your iPhone is locked."
        case .invalidToken:
            "Wallet history needs to be refreshed. Try again."
        }
    }

    private static func linkingErrorMessage(_ error: AccountLinkingError) -> String {
        switch error {
        case .notConfigured:
            "Configure your budget-server endpoint and API key in Settings."
        case .unauthenticated:
            "API key was rejected. Check your key in Settings."
        case .unimplemented:
            "This budget-server does not support account linking yet."
        case .failedPrecondition(let message):
            message.isEmpty ? "This account can't be linked in its current state." : message
        case .unreachable(let reason):
            reason.isEmpty ? "Couldn't reach budget-server." : "Couldn't reach budget-server: \(reason)"
        case .other(let message):
            message.isEmpty ? "Server request failed." : message
        }
    }
}
