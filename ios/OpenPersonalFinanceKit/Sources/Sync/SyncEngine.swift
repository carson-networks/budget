import Domain
import Foundation
import os

public actor SyncEngine: SyncRunning {
    private static let maxBatchSize = 500

    private enum AccountResult {
        case `continue`
        case stop(SyncRunResult.Status)
    }

    private struct Totals {
        var inserted = 0
        var updated = 0
        var deleted = 0
        var unchanged = 0
        var accountCounts: [UUID: SyncRunResult.AccountCounts] = [:]

        mutating func add(_ result: PushChangesResult, for accountID: UUID) {
            inserted += result.inserted
            updated += result.updated
            deleted += result.deleted
            unchanged += result.unchanged

            let existing = accountCounts[accountID] ?? SyncRunResult.AccountCounts()
            let updatedCounts = SyncRunResult.AccountCounts(
                inserted: existing.inserted + result.inserted,
                updated: existing.updated + result.updated,
                deleted: existing.deleted + result.deleted,
                unchanged: existing.unchanged + result.unchanged
            )
            if !updatedCounts.isEmpty {
                accountCounts[accountID] = updatedCounts
            }
        }
    }

    private let settingsStore: any SettingsStoring
    private let financeData: any FinanceDataSource
    private let budgetAPI: any BudgetAPI
    private let pauseStateStore: (any PauseStateStoring)?
    private let appVersion: String
    private let now: @Sendable () -> Date
    private var lastRun: Task<SyncRunResult, Never>?

    public init(
        settingsStore: any SettingsStoring,
        financeData: any FinanceDataSource,
        budgetAPI: any BudgetAPI,
        pauseStateStore: (any PauseStateStoring)? = nil,
        appVersion: String = AppVersion.current.displayString,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.settingsStore = settingsStore
        self.financeData = financeData
        self.budgetAPI = budgetAPI
        self.pauseStateStore = pauseStateStore
        self.appVersion = appVersion
        self.now = now
    }

    @discardableResult
    public func run(trigger: SyncTrigger) async -> SyncRunResult {
        await enqueue {
            await self.performRun(trigger: trigger)
        }
    }

    @discardableResult
    public func syncAccount(financeKitAccountID: UUID) async -> SyncRunResult {
        await enqueue {
            await self.performRun(trigger: .manual, targetAccountID: financeKitAccountID)
        }
    }

    @discardableResult
    public func resync(financeKitAccountID: UUID) async -> SyncRunResult {
        await enqueue {
            await self.performResync(financeKitAccountID: financeKitAccountID)
        }
    }

    private func enqueue(_ operation: @escaping @Sendable () async -> SyncRunResult) async -> SyncRunResult {
        let previous = lastRun
        let task = Task {
            _ = await previous?.value
            guard !Task.isCancelled else {
                return SyncRunResult(status: .deferred)
            }
            return await operation()
        }
        lastRun = task
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if lastRun == task {
            lastRun = nil
        }
        return result
    }

    private func performResync(financeKitAccountID: UUID) async -> SyncRunResult {
        Log.logger.info("Starting full resync (account: \(financeKitAccountID.uuidString, privacy: .public))")

        let settings: ServerSettings
        do {
            guard let loaded = try await settingsStore.load() else {
                return SyncRunResult(status: .notConfigured)
            }
            settings = loaded
        } catch {
            Log.logger.error("Failed to load settings: \(String(describing: error), privacy: .public)")
            return SyncRunResult(status: .notConfigured)
        }

        try? await pauseStateStore?.clear(for: financeKitAccountID, appVersion: appVersion)
        do {
            _ = try await budgetAPI.resetAccountSync(
                endpoint: settings.endpoint,
                apiKey: settings.apiKey,
                financeKitAccountID: financeKitAccountID
            )
        } catch BudgetAPIError.unauthenticated {
            return SyncRunResult(status: .unauthenticated)
        } catch {
            Log.logger.info("ResetAccountSync deferred: \(String(describing: error), privacy: .public)")
            return SyncRunResult(status: .deferred)
        }

        return await performRun(trigger: .manual, targetAccountID: financeKitAccountID)
    }

    private func performRun(trigger: SyncTrigger, targetAccountID: UUID? = nil) async -> SyncRunResult {
        Log.logger.info("Starting sync run (trigger: \(trigger.rawValue, privacy: .public))")

        let settings: ServerSettings
        do {
            guard let loaded = try await settingsStore.load() else {
                return SyncRunResult(status: .notConfigured)
            }
            settings = loaded
        } catch {
            Log.logger.error("Failed to load settings: \(String(describing: error), privacy: .public)")
            return SyncRunResult(status: .notConfigured)
        }

        let budgetAccounts: [BudgetAccount]
        do {
            budgetAccounts = try await budgetAPI.listAccounts(endpoint: settings.endpoint, apiKey: settings.apiKey)
        } catch BudgetAPIError.unauthenticated {
            return SyncRunResult(status: .unauthenticated)
        } catch {
            Log.logger.info("ListAccounts deferred: \(String(describing: error), privacy: .public)")
            return SyncRunResult(status: .deferred)
        }

        let walletAccounts: [WalletAccount]
        do {
            walletAccounts = try await financeData.accounts()
        } catch FinanceDataError.notAuthorized {
            return SyncRunResult(status: .notAuthorized)
        } catch {
            Log.logger.info("Wallet accounts read deferred: \(String(describing: error), privacy: .public)")
            return SyncRunResult(status: .deferred)
        }

        let pausedIDs: Set<UUID> =
            if trigger == .manual {
                []
            } else {
                (try? await pauseStateStore?.pausedAccountIDs(appVersion: appVersion)) ?? []
            }

        let walletAccountsByID = Dictionary(uniqueKeysWithValues: walletAccounts.map { ($0.id, $0) })
        var totals = Totals()

        for budgetAccount in budgetAccounts where budgetAccount.ownedByCaller {
            let activeFKIDs =
                budgetAccount.syncStates.isEmpty
                ? budgetAccount.financeKitAccountIDs
                : budgetAccount.syncStates.map(\.financeKitAccountID)
            for fkID in activeFKIDs where targetAccountID == nil || fkID == targetAccountID {
                if pausedIDs.contains(fkID) {
                    continue
                }
                if trigger == .manual {
                    try? await pauseStateStore?.clear(for: fkID, appVersion: appVersion)
                }
                guard let walletAccount = walletAccountsByID[fkID] else { continue }
                if Task.isCancelled {
                    return SyncRunResult(
                        status: .deferred,
                        inserted: totals.inserted,
                        updated: totals.updated,
                        deleted: totals.deleted,
                        unchanged: totals.unchanged,
                        accountCounts: totals.accountCounts
                    )
                }
                let syncState =
                    budgetAccount.syncStates.first { $0.financeKitAccountID == fkID }
                    ?? AccountSyncState(financeKitAccountID: fkID)

                let outcome = await syncAccount(
                    walletAccount: walletAccount,
                    initialState: syncState,
                    settings: settings,
                    totals: &totals
                )
                if case .stop(let status) = outcome {
                    return SyncRunResult(
                        status: status,
                        inserted: totals.inserted,
                        updated: totals.updated,
                        deleted: totals.deleted,
                        unchanged: totals.unchanged,
                        accountCounts: totals.accountCounts
                    )
                }
            }
        }

        return SyncRunResult(
            status: .completed,
            inserted: totals.inserted,
            updated: totals.updated,
            deleted: totals.deleted,
            unchanged: totals.unchanged,
            accountCounts: totals.accountCounts
        )
    }

    private func syncAccount(
        walletAccount: WalletAccount,
        initialState: AccountSyncState,
        settings: ServerSettings,
        totals: inout Totals
    ) async -> AccountResult {
        var expectedSyncVersion = initialState.syncVersion
        var sinceToken = initialState.transactionToken
        var needsReconcile = initialState.needsReconcile
        var retriedInvalidToken = false

        while true {
            do {
                let chunks = financeData.transactionChangeChunks(accountID: walletAccount.id, since: sinceToken)
                // FinanceKit can yield one-transaction chunks, so merge consecutive chunks into one push.
                var pending = PendingChanges()
                for try await chunk in chunks {
                    try Task.checkCancellation()
                    pending.merge(chunk)
                    if pending.count >= Self.maxBatchSize, let merged = pending.take() {
                        try await push(
                            merged,
                            accountID: walletAccount.id,
                            settings: settings,
                            expectedSyncVersion: &expectedSyncVersion,
                            totals: &totals
                        )
                    }
                }
                if let merged = pending.take() {
                    try await push(
                        merged,
                        accountID: walletAccount.id,
                        settings: settings,
                        expectedSyncVersion: &expectedSyncVersion,
                        totals: &totals
                    )
                }

                try Task.checkCancellation()
                let balance = try await financeData.currentBalance(forAccountID: walletAccount.id)
                let reconcileIDs: [UUID]?
                if needsReconcile {
                    let liveTransactions = try await financeData.transactions(accountID: walletAccount.id)
                    reconcileIDs = liveTransactions.filter { $0.status != .rejected }.map(\.id)
                } else {
                    reconcileIDs = nil
                }
                let creditLimit = walletAccount.kind == .liability ? walletAccount.creditLimit : nil
                let trailingRequest = PushChangesRequest(
                    financeKitAccountID: walletAccount.id,
                    expectedSyncVersion: expectedSyncVersion,
                    balanceSnapshot: balance,
                    creditLimit: creditLimit,
                    reconcileTransactionIDs: reconcileIDs
                )
                let trailingResult = try await budgetAPI.pushChanges(
                    endpoint: settings.endpoint,
                    apiKey: settings.apiKey,
                    request: trailingRequest
                )
                expectedSyncVersion = trailingResult.syncVersion
                totals.add(trailingResult, for: walletAccount.id)
                try? await pauseStateStore?.clear(for: walletAccount.id, appVersion: appVersion)
                return .continue
            } catch FinanceDataError.invalidToken {
                guard !retriedInvalidToken else {
                    return .stop(.deferred)
                }
                retriedInvalidToken = true
                do {
                    expectedSyncVersion = try await budgetAPI.resetAccountSync(
                        endpoint: settings.endpoint,
                        apiKey: settings.apiKey,
                        financeKitAccountID: walletAccount.id
                    )
                    sinceToken = nil
                    needsReconcile = true
                } catch BudgetAPIError.unauthenticated {
                    return .stop(.unauthenticated)
                } catch BudgetAPIError.notFound {
                    return .continue
                } catch {
                    return .stop(.deferred)
                }
            } catch FinanceDataError.notAuthorized {
                return .stop(.notAuthorized)
            } catch FinanceDataError.dataUnavailable {
                return .stop(.deferred)
            } catch BudgetAPIError.unauthenticated {
                return .stop(.unauthenticated)
            } catch BudgetAPIError.invalidArgument {
                _ = try? await pauseStateStore?.recordInvalidArgument(
                    for: walletAccount.id,
                    appVersion: appVersion,
                    now: now()
                )
                return .continue
            } catch BudgetAPIError.notFound, BudgetAPIError.aborted, BudgetAPIError.failedPrecondition {
                return .continue
            } catch is CancellationError {
                return .stop(.deferred)
            } catch {
                return .stop(.deferred)
            }
        }
    }

    private func push(
        _ chunk: WalletTransactionChunk,
        accountID: UUID,
        settings: ServerSettings,
        expectedSyncVersion: inout Int64,
        totals: inout Totals
    ) async throws {
        let batches = Self.splitChunk(chunk, maxBatchSize: Self.maxBatchSize)
        for (index, batch) in batches.enumerated() {
            try Task.checkCancellation()
            let isFinalBatch = index == batches.count - 1
            let request = PushChangesRequest(
                financeKitAccountID: accountID,
                upserted: batch.upserted,
                deletedIDs: batch.deletedIDs,
                expectedSyncVersion: expectedSyncVersion,
                nextTransactionToken: isFinalBatch ? chunk.newToken : nil
            )
            let result = try await budgetAPI.pushChanges(
                endpoint: settings.endpoint,
                apiKey: settings.apiKey,
                request: request
            )
            expectedSyncVersion = result.syncVersion
            totals.add(result, for: accountID)
        }
    }

    private static func splitChunk(
        _ chunk: WalletTransactionChunk,
        maxBatchSize: Int
    ) -> [(upserted: [WalletTransaction], deletedIDs: [UUID])] {
        let upserted = chunk.inserted + chunk.updated
        let deletedIDs = chunk.deleted
        guard !upserted.isEmpty || !deletedIDs.isEmpty else {
            return [(upserted: [], deletedIDs: [])]
        }

        var batches: [(upserted: [WalletTransaction], deletedIDs: [UUID])] = []
        var upsertedIndex = 0
        var deletedIndex = 0

        while upsertedIndex < upserted.count || deletedIndex < deletedIDs.count {
            let upsertedEnd = min(upsertedIndex + maxBatchSize, upserted.count)
            let batchUpserted = Array(upserted[upsertedIndex..<upsertedEnd])
            upsertedIndex = upsertedEnd

            let remainingCapacity = maxBatchSize - batchUpserted.count
            let deletedEnd = min(deletedIndex + remainingCapacity, deletedIDs.count)
            let batchDeleted = Array(deletedIDs[deletedIndex..<deletedEnd])
            deletedIndex = deletedEnd

            batches.append((upserted: batchUpserted, deletedIDs: batchDeleted))
        }
        return batches
    }
}

// Coalesces chunks by transaction ID so the latest change wins and an ID is never both upserted and deleted.
private struct PendingChanges {
    private var upserted: [UUID: WalletTransaction] = [:]
    private var upsertOrder: [UUID] = []
    private var deleted: [UUID] = []
    private var deletedSet: Set<UUID> = []
    private var token: Data?

    var count: Int { upsertOrder.count + deleted.count }

    mutating func merge(_ chunk: WalletTransactionChunk) {
        for transaction in chunk.inserted + chunk.updated {
            if deletedSet.remove(transaction.id) != nil {
                deleted.removeAll { $0 == transaction.id }
            }
            if upserted.updateValue(transaction, forKey: transaction.id) == nil {
                upsertOrder.append(transaction.id)
            }
        }
        for id in chunk.deleted {
            if upserted.removeValue(forKey: id) != nil {
                upsertOrder.removeAll { $0 == id }
            }
            if deletedSet.insert(id).inserted {
                deleted.append(id)
            }
        }
        token = chunk.newToken
    }

    mutating func take() -> WalletTransactionChunk? {
        guard let token else { return nil }
        let chunk = WalletTransactionChunk(
            inserted: upsertOrder.compactMap { upserted[$0] },
            deleted: deleted,
            newToken: token
        )
        self = PendingChanges()
        return chunk
    }
}
