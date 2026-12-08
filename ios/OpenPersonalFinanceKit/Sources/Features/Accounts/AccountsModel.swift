import Domain
import Foundation
import Observation
import os

@Observable
public final class AccountsModel {
    public enum Failure: Equatable, Sendable {
        case notConfigured
        case notAuthorized
        case unauthenticated
        case dataUnavailable
        case unreachable(String)
        case other(String)
    }

    public private(set) var rows: [AccountJoin.Row] = []
    public private(set) var isLoading = false
    public private(set) var isMutating = false
    public private(set) var failure: Failure?
    public private(set) var actionError: String?
    public private(set) var showsStaleSyncBanner = false
    public private(set) var pausedAccountIDs: Set<UUID> = []

    private var walletAccounts: [WalletAccount] = []
    private var budgetAccounts: [BudgetAccount] = []
    private var hasLoaded = false
    private var activeLinkTarget: AccountLink.Target?
    package private(set) var postLinkSync: Task<Void, Never>?

    private let source: any FinanceDataSource
    private let api: any BudgetAPI
    private let settingsStore: any SettingsStoring
    private let scheduleStore: any ScheduleStoring
    private let syncStatus: SyncStatusModel?
    private let pauseStateStore: (any PauseStateStoring)?
    private let appVersion: String
    private let now: () -> Date

    public init(
        source: any FinanceDataSource,
        api: any BudgetAPI,
        settingsStore: any SettingsStoring,
        scheduleStore: any ScheduleStoring,
        syncStatus: SyncStatusModel? = nil,
        pauseStateStore: (any PauseStateStoring)? = nil,
        appVersion: String = AppVersion.current.displayString,
        now: @escaping () -> Date = { Date() }
    ) {
        self.source = source
        self.api = api
        self.settingsStore = settingsStore
        self.scheduleStore = scheduleStore
        self.syncStatus = syncStatus
        self.pauseStateStore = pauseStateStore
        self.appVersion = appVersion
        self.now = now
    }

    public func loadIfNeeded() async {
        if hasLoaded {
            await refreshStaleness()
            return
        }
        await load()
    }

    public func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            guard let settings = try await settingsStore.load() else {
                rows = []
                showsStaleSyncBanner = false
                failure = .notConfigured
                return
            }
            let auth = try await source.authorizationStatus()
            guard auth == .authorized else {
                rows = []
                showsStaleSyncBanner = false
                failure = .notAuthorized
                return
            }

            async let fetchedWallet = source.accounts()
            async let fetchedBudget = api.listAccounts(endpoint: settings.endpoint, apiKey: settings.apiKey)

            walletAccounts = try await fetchedWallet
            budgetAccounts = try await fetchedBudget
            rows = AccountJoin.join(walletAccounts: walletAccounts, budgetAccounts: budgetAccounts)
            pausedAccountIDs = (try? await pauseStateStore?.pausedAccountIDs(appVersion: appVersion)) ?? []
            await refreshStaleness()
            failure = nil
            hasLoaded = true
        } catch let error as FinanceDataError {
            Log.logger.error("Accounts Wallet read failed: \(String(describing: error), privacy: .public)")
            failure = Self.failure(for: error)
        } catch let error as BudgetAPIError {
            Log.logger.error("Accounts server read failed: \(String(describing: error), privacy: .public)")
            failure = Self.failure(for: error)
        } catch {
            Log.logger.error("Accounts load failed: \(String(describing: error), privacy: .public)")
            failure = .other(error.localizedDescription)
        }
    }

    public func linkCandidates(for walletAccount: WalletAccount) -> [BudgetAccount] {
        AccountJoin.linkCandidates(for: walletAccount, in: budgetAccounts, walletAccounts: walletAccounts)
    }

    @discardableResult
    public func addNewAccount(walletAccount: WalletAccount, customName: String) async -> Bool {
        let trimmed = customName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? walletAccount.displayName : trimmed
        let link = AccountLink(
            financeKitAccountID: walletAccount.id,
            target: .newAccount(
                AccountLink.NewAccount(
                    name: name,
                    type: walletAccount.budgetAccountType,
                    subType: walletAccount.budgetAccountSubType,
                    currencyCode: walletAccount.currencyCode,
                    institutionName: walletAccount.institutionName
                )
            ),
            takeOver: false
        )
        return await performLink(link)
    }

    @discardableResult
    public func linkToExistingAccount(walletAccount: WalletAccount, existingAccountID: UUID) async -> Bool {
        let link = AccountLink(
            financeKitAccountID: walletAccount.id,
            target: .existingAccount(existingAccountID),
            takeOver: true
        )
        return await performLink(link)
    }

    public func takeOver(walletAccount: WalletAccount, budgetAccount: BudgetAccount) async {
        let link = AccountLink(
            financeKitAccountID: walletAccount.id,
            target: .existingAccount(budgetAccount.id),
            takeOver: true
        )
        _ = await performLink(link)
    }

    public func unlink(financeKitAccountID: UUID) async {
        guard !isMutating else { return }
        isMutating = true
        defer { isMutating = false }

        do {
            guard let settings = try await settingsStore.load() else {
                actionError = "Server settings are not configured."
                return
            }
            try await api.unlinkAccount(
                endpoint: settings.endpoint,
                apiKey: settings.apiKey,
                financeKitAccountID: financeKitAccountID
            )
            actionError = nil
            await load()
        } catch let error as BudgetAPIError {
            Log.logger.error("Unlink account failed: \(String(describing: error), privacy: .public)")
            actionError = Self.actionMessage(for: error)
        } catch {
            Log.logger.error("Unlink account failed: \(String(describing: error), privacy: .public)")
            actionError = error.localizedDescription
        }
    }

    public func refreshStaleness() async {
        let frequency: SyncFrequency?
        do {
            frequency = try await scheduleStore.frequency()
        } catch {
            Log.logger.warning(
                "Failed to read sync schedule for staleness check: \(String(describing: error), privacy: .public)")
            showsStaleSyncBanner = false
            return
        }
        let currentTime = now()
        showsStaleSyncBanner = rows.contains { row in
            guard case .syncing(_, let budget) = row.state else { return false }
            return SyncStaleness.isStale(lastSyncedAt: budget.lastSyncedAt, frequency: frequency, now: currentTime)
        }
    }

    public var isLinkingNewAccount: Bool {
        if case .newAccount = activeLinkTarget {
            return true
        }
        return false
    }

    public func isLinkingExistingAccount(_ accountID: UUID) -> Bool {
        activeLinkTarget == .existingAccount(accountID)
    }

    public func dismissActionError() {
        actionError = nil
    }

    private func performLink(_ link: AccountLink) async -> Bool {
        guard !isMutating else { return false }
        isMutating = true
        activeLinkTarget = link.target
        defer {
            isMutating = false
            activeLinkTarget = nil
        }

        do {
            guard let settings = try await settingsStore.load() else {
                actionError = "Server settings are not configured."
                return false
            }
            _ = try await api.linkAccount(endpoint: settings.endpoint, apiKey: settings.apiKey, link: link)
            actionError = nil
        } catch let error as BudgetAPIError {
            Log.logger.error("Link account failed: \(String(describing: error), privacy: .public)")
            actionError = Self.actionMessage(for: error)
            return false
        } catch {
            Log.logger.error("Link account failed: \(String(describing: error), privacy: .public)")
            actionError = error.localizedDescription
            return false
        }

        await load()
        startPostLinkSync(financeKitAccountID: link.financeKitAccountID)
        return true
    }

    // Not awaited: a new link has no history token, so its first sync can replay years of Wallet history.
    private func startPostLinkSync(financeKitAccountID: UUID) {
        guard let syncStatus else { return }
        postLinkSync = Task {
            await syncStatus.syncAccount(financeKitAccountID: financeKitAccountID)
            await load()
        }
    }

    private static func failure(for error: FinanceDataError) -> Failure {
        switch error {
        case .notAuthorized: .notAuthorized
        case .dataUnavailable: .dataUnavailable
        case .invalidToken: .other("Wallet history token is invalid.")
        }
    }

    private static func failure(for error: BudgetAPIError) -> Failure {
        switch error {
        case .unauthenticated: .unauthenticated
        case .unreachable(let reason): .unreachable(reason)
        case .notFound, .failedPrecondition, .aborted, .invalidArgument, .unimplemented, .other:
            .other(actionMessage(for: error))
        }
    }

    private static func actionMessage(for error: BudgetAPIError) -> String {
        switch error {
        case .unauthenticated: "API key was rejected. Check Settings."
        case .notFound: "Account or link was not found on the server."
        case .failedPrecondition: "Account is owned by another key or cannot be linked."
        case .aborted: "Sync state changed on another device. Try again."
        case .invalidArgument: "Server rejected the request."
        case .unimplemented: "Server does not support this action yet."
        case .unreachable(let reason): reason.isEmpty ? "Couldn't reach server." : "Couldn't reach server: \(reason)"
        case .other(let message): message.isEmpty ? "Request failed." : message
        }
    }
}
