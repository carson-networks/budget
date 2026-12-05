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
        public var id: UUID { account.id }
    }

    public private(set) var authorization: WalletAuthorization?
    public private(set) var accounts: [AccountSummary] = []
    public private(set) var callLogEntries: [APICallEntry] = []
    public private(set) var failure: Failure?
    private var hasLoaded = false
    private let source: any FinanceDataSource
    private let callLog: any CallLogStoring

    public init(source: any FinanceDataSource, callLog: any CallLogStoring) {
        self.source = source
        self.callLog = callLog
    }

    // Keeps existing snapshot when the screen reappears; pull to refresh reloads.
    public func loadIfNeeded() async {
        guard !hasLoaded else { return }
        await load()
    }

    public func load() async {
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
                summaries.append(Self.summary(for: account, balance: balance, transactions: transactions))
            }
            accounts = summaries
            hasLoaded = true
            failure = nil
        } catch {
            Log.logger.error("Diagnostics read failed: \(String(describing: error), privacy: .public)")
            failure = Self.failure(for: error)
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
        transactions: [WalletTransaction]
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
            dateRange: dates.min().flatMap { first in dates.max().map { first...$0 } }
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
