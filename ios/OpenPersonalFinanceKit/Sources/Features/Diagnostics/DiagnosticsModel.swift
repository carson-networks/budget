import Domain
import Foundation
import Observation
import os

@Observable
public final class DiagnosticsModel {
    public enum Failure: Equatable, Sendable {
        case notAuthorized
        case dataUnavailable
        case other
    }

    public struct StatusCount: Identifiable, Sendable {
        public let status: WalletTransaction.Status
        public let count: Int
        public var id: WalletTransaction.Status { status }
    }

    public struct AccountSummary: Identifiable, Sendable {
        public let account: WalletAccount
        public let balance: WalletBalance?
        public let transactions: [WalletTransaction]
        public let statusCounts: [StatusCount]
        public let dateRange: ClosedRange<Date>?
        public let syncState: AccountSyncState?
        public var id: UUID { account.id }
    }

    public private(set) var authorization: WalletAuthorization?
    public private(set) var accounts: [AccountSummary] = []
    public private(set) var callLogEntries: [APICallEntry] = []
    public private(set) var failure: Failure?
    private var hasLoaded = false
    private let source: any FinanceDataSource
    private let callLog: any CallLogStoring
    private let api: any BudgetAPI
    private let settingsStore: any SettingsStoring

    public init(
        source: any FinanceDataSource,
        callLog: any CallLogStoring,
        api: any BudgetAPI,
        settingsStore: any SettingsStoring
    ) {
        self.source = source
        self.callLog = callLog
        self.api = api
        self.settingsStore = settingsStore
    }

    // Keeps existing snapshot when the screen reappears; pull to refresh reloads.
    public func loadIfNeeded() async {
        guard !hasLoaded else { return }
        await load()
    }

    public func load() async {
        let syncStates = await loadServerSyncStates()
        await loadCallLog()
        do {
            let status = try await source.authorizationStatus()
            authorization = status
            guard status == .authorized else {
                accounts = []
                failure = .notAuthorized
                return
            }
            let walletAccounts = try await source.accounts()
            var summaries: [AccountSummary] = []
            for account in walletAccounts {
                let balance = try await source.currentBalance(forAccountID: account.id)
                let transactions = try await source.transactions(accountID: account.id)
                summaries.append(
                    Self.summary(
                        for: account,
                        balance: balance,
                        transactions: transactions,
                        syncState: syncStates[account.id]
                    )
                )
            }
            accounts = summaries
            hasLoaded = true
            failure = nil
        } catch {
            Log.logger.error("Diagnostics read failed: \(String(describing: error), privacy: .public)")
            failure = Self.failure(for: error)
        }
    }

    private func loadServerSyncStates() async -> [UUID: AccountSyncState] {
        do {
            guard let settings = try await settingsStore.load() else { return [:] }
            let serverAccounts = try await api.listAccounts(endpoint: settings.endpoint, apiKey: settings.apiKey)
            var byAccountID: [UUID: AccountSyncState] = [:]
            for account in serverAccounts where account.ownedByCaller {
                for state in account.syncStates {
                    byAccountID[state.financeKitAccountID] = state
                }
            }
            return byAccountID
        } catch {
            Log.logger.warning(
                "Diagnostics server sync state read failed: \(String(describing: error), privacy: .public)")
            return [:]
        }
    }

    public func loadCallLog() async {
        do {
            callLogEntries = try await callLog.entries().reversed()
        } catch {
            Log.logger.warning("Loading server call log failed: \(String(describing: error), privacy: .public)")
        }
    }

    private static func summary(
        for account: WalletAccount,
        balance: WalletBalance?,
        transactions: [WalletTransaction],
        syncState: AccountSyncState?
    ) -> AccountSummary {
        let sorted = transactions.sorted { $0.transactionDate > $1.transactionDate }
        let dates = sorted.map(\.transactionDate)
        let counts = Dictionary(grouping: sorted, by: \.status)
        return AccountSummary(
            account: account,
            balance: balance,
            transactions: sorted,
            statusCounts: WalletTransaction.Status.allCases.compactMap { status in
                counts[status].map { StatusCount(status: status, count: $0.count) }
            },
            dateRange: dates.min().flatMap { first in dates.max().map { first...$0 } },
            syncState: syncState
        )
    }

    private static func failure(for error: any Error) -> Failure {
        switch error as? FinanceDataError {
        case .notAuthorized: .notAuthorized
        case .dataUnavailable: .dataUnavailable
        case .invalidToken, nil: .other
        }
    }
}
