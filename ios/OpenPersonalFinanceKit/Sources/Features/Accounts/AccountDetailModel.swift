import Domain
import Foundation
import Observation
import os

@Observable
public final class AccountDetailModel {
    public struct StatusCount: Identifiable, Equatable, Sendable {
        public let status: WalletTransaction.Status
        public let count: Int
        public var id: WalletTransaction.Status { status }
    }

    public private(set) var accountName = "Account"
    public private(set) var institutionName: String?
    public private(set) var accountKind: WalletAccount.Kind?
    public private(set) var currencyCode = "USD"
    public private(set) var balance: Decimal?
    public private(set) var walletBalance: WalletBalance?
    public private(set) var creditLimit: Decimal?
    public private(set) var lastSyncedAt: Date?
    public private(set) var syncState: AccountSyncState?
    public private(set) var transactions: [WalletTransaction] = []
    public private(set) var statusCounts: [StatusCount] = []
    public private(set) var transactionDateRange: ClosedRange<Date>?
    public private(set) var isLoading = false
    public private(set) var isSyncing = false
    public private(set) var isUnlinking = false
    public private(set) var didUnlink = false
    public private(set) var errorMessage: String?

    public let financeKitAccountID: UUID
    private let syncRunner: any SyncRunning
    private let api: any BudgetAPI
    private let settingsStore: any SettingsStoring
    private let source: any FinanceDataSource

    public init(
        financeKitAccountID: UUID,
        syncRunner: any SyncRunning,
        api: any BudgetAPI,
        settingsStore: any SettingsStoring,
        source: any FinanceDataSource
    ) {
        self.financeKitAccountID = financeKitAccountID
        self.syncRunner = syncRunner
        self.api = api
        self.settingsStore = settingsStore
        self.source = source
    }

    public func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            guard let settings = try await settingsStore.load() else {
                errorMessage = "Server settings are not configured."
                return
            }
            let budgetAccounts = try await api.listAccounts(endpoint: settings.endpoint, apiKey: settings.apiKey)
            let budgetAccount = budgetAccounts.first { $0.financeKitAccountIDs.contains(financeKitAccountID) }
            let walletAccount = try? await source.accounts().first { $0.id == financeKitAccountID }
            let fetchedWalletBalance = try? await source.currentBalance(forAccountID: financeKitAccountID)
            let fetchedTransactions =
                (try? await source.transactions(accountID: financeKitAccountID))?
                .sorted { $0.transactionDate > $1.transactionDate } ?? []

            accountName = budgetAccount?.name ?? walletAccount?.displayName ?? "Account"
            institutionName = walletAccount?.institutionName
            accountKind = walletAccount?.kind
            currencyCode = walletAccount?.currencyCode ?? "USD"
            balance = budgetAccount?.balance
            walletBalance = fetchedWalletBalance
            creditLimit =
                budgetAccount?.creditLimit
                ?? (walletAccount?.kind == .liability ? walletAccount?.creditLimit : nil)
            lastSyncedAt = budgetAccount?.lastSyncedAt
            syncState =
                budgetAccount?.ownedByCaller == true
                ? budgetAccount?.syncStates.first { $0.financeKitAccountID == financeKitAccountID }
                : nil
            transactions = fetchedTransactions
            let counts = Dictionary(grouping: fetchedTransactions, by: \.status)
            statusCounts = WalletTransaction.Status.allCases.compactMap { status in
                counts[status].map { StatusCount(status: status, count: $0.count) }
            }
            let dates = fetchedTransactions.map(\.transactionDate)
            transactionDateRange = dates.min().flatMap { first in dates.max().map { first...$0 } }
            errorMessage = nil
        } catch let error as BudgetAPIError {
            Log.logger.error("Account detail load failed: \(String(describing: error), privacy: .public)")
            errorMessage = Self.message(for: error)
        } catch {
            Log.logger.error("Account detail load failed: \(String(describing: error), privacy: .public)")
            errorMessage = error.localizedDescription
        }
    }

    public func syncNow() async {
        guard !isSyncing, !isUnlinking else { return }
        isSyncing = true
        defer { isSyncing = false }

        let result = await syncRunner.syncAccount(financeKitAccountID: financeKitAccountID)
        applySyncResult(result)
        if result.status == .completed {
            await load()
        }
    }

    public func fullResync() async {
        guard !isSyncing, !isUnlinking else { return }
        isSyncing = true
        defer { isSyncing = false }

        let result = await syncRunner.resync(financeKitAccountID: financeKitAccountID)
        applySyncResult(result)
        if result.status == .completed {
            await load()
        }
    }

    public func stopSyncing() async {
        guard !isSyncing, !isUnlinking else { return }
        isUnlinking = true
        defer { isUnlinking = false }

        do {
            guard let settings = try await settingsStore.load() else {
                errorMessage = "Server settings are not configured."
                return
            }
            try await api.unlinkAccount(
                endpoint: settings.endpoint,
                apiKey: settings.apiKey,
                financeKitAccountID: financeKitAccountID
            )
            errorMessage = nil
            didUnlink = true
        } catch let error as BudgetAPIError {
            Log.logger.error("Stop syncing failed: \(String(describing: error), privacy: .public)")
            errorMessage = Self.message(for: error)
        } catch {
            Log.logger.error("Stop syncing failed: \(String(describing: error), privacy: .public)")
            errorMessage = error.localizedDescription
        }
    }

    public func dismissError() {
        errorMessage = nil
    }

    private func applySyncResult(_ result: SyncRunResult) {
        switch result.status {
        case .completed:
            errorMessage = nil
        case .unauthenticated:
            errorMessage = "The server rejected your API key. Check Settings."
        case .notAuthorized:
            errorMessage = "Wallet access is off. Re-enable it in iOS Settings."
        case .notConfigured:
            errorMessage = "Server settings are not configured."
        case .deferred:
            errorMessage = "Sync could not complete right now and will retry later."
        }
    }

    private static func message(for error: BudgetAPIError) -> String {
        switch error {
        case .unauthenticated: "The server rejected your API key. Check Settings."
        case .notFound: "This account is no longer linked on the server."
        case .failedPrecondition: "This account cannot be modified right now."
        case .aborted: "Another sync updated this account first. Try again."
        case .invalidArgument: "The server rejected the account data."
        case .unimplemented: "The server does not support this operation yet."
        case .unreachable(let message): message.isEmpty ? "Could not reach the server." : message
        case .other(let message): message.isEmpty ? "Request failed." : message
        }
    }
}
