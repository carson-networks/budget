import Domain
import Foundation
import Observation
import os

@Observable
public final class SyncStatusModel {
    public enum Banner: Equatable, Sendable {
        case unauthenticated
        case unreachableOver24Hours
        case notAuthorized
    }

    public struct AccountSyncStatus: Equatable, Sendable {
        public enum Tone: Equatable, Sendable {
            case positive
            case warning
            case error
            case neutral
        }

        public let text: String
        public let tone: Tone

        public init(text: String, tone: Tone) {
            self.text = text
            self.tone = tone
        }
    }

    private static let unreachableBannerThreshold: TimeInterval = 24 * 60 * 60

    public var isSyncing: Bool { isSyncingAll || !syncingAccountIDs.isEmpty }
    public private(set) var lastResult: SyncRunResult?
    public private(set) var lastSyncAt: Date?
    public private(set) var banner: Banner?

    private var isSyncingAll = false
    private var syncingAccountIDs: Set<UUID> = []
    // nil when lastResult came from a run over every account.
    private var lastResultAccountID: UUID?
    private var lastAttemptAt: Date?
    private let runner: any SyncRunning
    private let callLog: any CallLogStoring
    private let now: () -> Date

    public init(
        runner: any SyncRunning,
        callLog: any CallLogStoring,
        now: @escaping () -> Date = { Date() }
    ) {
        self.runner = runner
        self.callLog = callLog
        self.now = now
    }

    public func load() async {
        await refreshBanner()
    }

    public func syncNow() async {
        await runSync(trigger: .manual)
    }

    public func syncOnForeground() async {
        guard SyncThrottle.shouldSync(lastSyncAt: lastAttemptAt, now: now()) else { return }
        await runSync(trigger: .foreground)
    }

    // Not skipped while a full run is active: that run may have started before this account was linked.
    public func syncAccount(financeKitAccountID: UUID) async {
        guard !syncingAccountIDs.contains(financeKitAccountID) else { return }
        syncingAccountIDs.insert(financeKitAccountID)
        defer { syncingAccountIDs.remove(financeKitAccountID) }

        let result = await runner.syncAccount(financeKitAccountID: financeKitAccountID)
        record(result, accountID: financeKitAccountID)
        await refreshBanner()
    }

    public func accountStatus(financeKitAccountID: UUID, lastSyncedAt: Date?) -> AccountSyncStatus {
        if isSyncingAll || syncingAccountIDs.contains(financeKitAccountID) {
            return AccountSyncStatus(text: "Syncing…", tone: .neutral)
        }
        if let result = lastResult, lastResultAccountID == nil || lastResultAccountID == financeKitAccountID {
            switch result.status {
            case .completed:
                let counts = result.accountCounts[financeKitAccountID] ?? SyncRunResult.AccountCounts()
                return AccountSyncStatus(text: Self.completedSummary(for: counts), tone: .positive)
            case .unauthenticated:
                return AccountSyncStatus(text: "API Key Rejected", tone: .error)
            case .notAuthorized:
                return AccountSyncStatus(text: "Wallet Access Off", tone: .error)
            case .deferred:
                if banner == .unreachableOver24Hours {
                    return AccountSyncStatus(text: "Server Unreachable", tone: .error)
                }
                return AccountSyncStatus(text: "Will Retry", tone: .warning)
            case .notConfigured:
                return AccountSyncStatus(text: "Not Configured", tone: .neutral)
            }
        }
        switch banner {
        case .unauthenticated:
            return AccountSyncStatus(text: "API Key Rejected", tone: .error)
        case .notAuthorized:
            return AccountSyncStatus(text: "Wallet Access Off", tone: .error)
        case .unreachableOver24Hours:
            return AccountSyncStatus(text: "Server Unreachable", tone: .error)
        case nil:
            if let lastSyncedAt {
                let formatted = lastSyncedAt.formatted(date: .abbreviated, time: .shortened)
                return AccountSyncStatus(text: "Synced \(formatted)", tone: .positive)
            }
            return AccountSyncStatus(text: "Syncing", tone: .positive)
        }
    }

    private func runSync(trigger: SyncTrigger) async {
        guard !isSyncing else { return }
        isSyncingAll = true
        defer { isSyncingAll = false }

        lastAttemptAt = now()
        let result = await runner.run(trigger: trigger)
        record(result, accountID: nil)
        await refreshBanner()
    }

    private func record(_ result: SyncRunResult, accountID: UUID?) {
        lastResult = result
        lastResultAccountID = accountID
        if result.status == .completed {
            lastSyncAt = now()
        }
    }

    private func refreshBanner() async {
        if let result = lastResult {
            switch result.status {
            case .unauthenticated:
                banner = .unauthenticated
                return
            case .notAuthorized:
                banner = .notAuthorized
                return
            case .completed, .notConfigured:
                banner = nil
                return
            case .deferred:
                break
            }
        }

        do {
            let entries = try await callLog.entries()
            banner = Self.bannerFromCallLog(entries, now: now())
        } catch {
            Log.logger.warning(
                "Failed to read call log for sync banner: \(String(describing: error), privacy: .public)")
        }
    }

    private static func bannerFromCallLog(_ entries: [APICallEntry], now: Date) -> Banner? {
        guard let latest = entries.last else { return nil }
        if latest.outcome == .unauthenticated {
            return .unauthenticated
        }
        var earliestUnreachable: Date?
        for entry in entries.reversed() {
            guard entry.outcome == .unreachable else { break }
            earliestUnreachable = entry.date
        }
        if let earliestUnreachable, now.timeIntervalSince(earliestUnreachable) > unreachableBannerThreshold {
            return .unreachableOver24Hours
        }
        return nil
    }

    private static func completedSummary(for counts: SyncRunResult.AccountCounts) -> String {
        var parts: [String] = []
        if counts.inserted > 0 {
            parts.append("\(counts.inserted) added")
        }
        if counts.updated > 0 {
            parts.append("\(counts.updated) updated")
        }
        if counts.deleted > 0 {
            parts.append("\(counts.deleted) removed")
        }
        if parts.isEmpty {
            return "Up to Date"
        }
        return parts.joined(separator: ", ")
    }
}
