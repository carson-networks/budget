import Domain
import Foundation
import os

// Records whether a background wake could read Wallet data, so phase 2 can see how often each trigger fires
// and whether Wallet data is readable while the phone is locked.
package struct WakeProbe: Sendable {
    private let source: any FinanceDataSource
    private let log: any LogStoring<WakeLogEntry>
    private let now: @Sendable () -> Date

    package init(
        source: any FinanceDataSource,
        log: any LogStoring<WakeLogEntry>,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.source = source
        self.log = log
        self.now = now
    }

    package func run(trigger: SyncTrigger, dataTypes: [WalletDataType]) async {
        let started = now()
        var outcome = WakeLogEntry.Outcome.cancelled
        var accountCount = 0
        // Shielded so a wake cancelled by willTerminate or an expired refresh still leaves its line.
        defer {
            let entry = WakeLogEntry(
                date: started,
                trigger: trigger,
                dataTypes: dataTypes,
                outcome: outcome,
                accountCount: accountCount,
                changeCount: 0
            )
            await withTaskCancellationShield { await record(entry) }
        }
        do {
            try Task.checkCancellation()
            let accounts = try await source.accounts()
            accountCount = accounts.count
            outcome = .succeeded
        } catch {
            outcome = Self.outcome(for: error)
        }
    }

    private func record(_ entry: WakeLogEntry) async {
        Log.logger.info(
            """
            Wake \(entry.trigger.rawValue, privacy: .public): \(entry.outcome.rawValue, privacy: .public), \
            \(entry.accountCount, privacy: .public) accounts
            """
        )
        do {
            try await log.append(entry)
        } catch {
            Log.logger.error("Writing the wake log failed: \(String(describing: error), privacy: .public)")
        }
    }

    private static func outcome(for error: any Error) -> WakeLogEntry.Outcome {
        if error is CancellationError {
            return .cancelled
        }
        switch error as? FinanceDataError {
        case .dataUnavailable: return .dataUnavailable
        case .notAuthorized: return .notAuthorized
        case .invalidToken: return .invalidToken
        case nil: return .failed
        }
    }
}
