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
    private var lastRun: Task<SyncRunResult, Never>?

    public init(
        settingsStore: any SettingsStoring,
        financeData: any FinanceDataSource,
        budgetAPI: any BudgetAPI
    ) {
        self.settingsStore = settingsStore
        self.financeData = financeData
        self.budgetAPI = budgetAPI
    }

    @discardableResult
    public func run(trigger: SyncTrigger) async -> SyncRunResult {
        let previous = lastRun
        let task = Task {
            _ = await previous?.value
            guard !Task.isCancelled else {
                return SyncRunResult(status: .deferred)
            }
            return await performRun(trigger: trigger)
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

    private func performRun(trigger: SyncTrigger) async -> SyncRunResult {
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

        let readableWalletIDs = Set(walletAccounts.map(\.id))
        var totals = Totals()

        for budgetAccount in budgetAccounts where budgetAccount.ownedByCaller {
            for fkID in budgetAccount.financeKitAccountIDs where readableWalletIDs.contains(fkID) {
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
                    financeKitAccountID: fkID,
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
        financeKitAccountID: UUID,
        initialState: AccountSyncState,
        settings: ServerSettings,
        totals: inout Totals
    ) async -> AccountResult {
        var expectedSyncVersion = initialState.syncVersion
        var sinceToken = initialState.transactionToken
        var retriedInvalidToken = false

        while true {
            do {
                let chunks = financeData.transactionChangeChunks(accountID: financeKitAccountID, since: sinceToken)
                for try await chunk in chunks {
                    try Task.checkCancellation()
                    let batches = Self.splitChunk(chunk, maxBatchSize: Self.maxBatchSize)
                    for (index, batch) in batches.enumerated() {
                        try Task.checkCancellation()
                        let isFinalBatch = index == batches.count - 1
                        let request = PushChangesRequest(
                            financeKitAccountID: financeKitAccountID,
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
                        totals.add(result, for: financeKitAccountID)
                    }
                }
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
                        financeKitAccountID: financeKitAccountID
                    )
                    sinceToken = nil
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
            } catch BudgetAPIError.notFound, BudgetAPIError.aborted {
                return .continue
            } catch is CancellationError {
                return .stop(.deferred)
            } catch {
                return .stop(.deferred)
            }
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
