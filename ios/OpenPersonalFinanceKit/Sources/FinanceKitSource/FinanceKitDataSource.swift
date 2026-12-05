import Domain
import FinanceKit
import Foundation
import os

public struct FinanceKitDataSource: FinanceDataSource {
    private let store: FinanceStore

    public init() {
        store = .shared
    }

    public func isDataAvailable() -> Bool {
        FinanceStore.isDataAvailable(.financialData)
    }

    public func authorizationStatus() async throws -> WalletAuthorization {
        do {
            return FinanceKitMapping.authorization(try await store.authorizationStatus())
        } catch {
            throw FinanceKitMapping.dataError(for: error) ?? error
        }
    }

    public func requestAuthorization() async throws -> WalletAuthorization {
        do {
            return FinanceKitMapping.authorization(try await store.requestAuthorization())
        } catch {
            throw FinanceKitMapping.dataError(for: error) ?? error
        }
    }

    public func accounts() async throws -> [WalletAccount] {
        do {
            let mapped = try await store.accounts(query: AccountQuery()).compactMap(FinanceKitMapping.account)
            Log.logger.info("Read accounts: \(mapped.count, privacy: .public) accounts")
            return mapped
        } catch let error as FinanceDataError {
            throw error
        } catch let error as CancellationError {
            throw error
        } catch {
            throw await translate(error)
        }
    }

    public func currentBalance(forAccountID accountID: UUID) async throws -> WalletBalance? {
        do {
            let mapped = try await store.accountBalances(query: AccountBalanceQuery()).map(FinanceKitMapping.balance)
            return FinanceKitMapping.latestBalance(mapped, forAccountID: accountID)
        } catch let error as FinanceDataError {
            throw error
        } catch let error as CancellationError {
            throw error
        } catch {
            throw await translate(error)
        }
    }

    public func transactions(accountID: UUID) async throws -> [WalletTransaction] {
        do {
            let query = TransactionQuery(
                sortDescriptors: [SortDescriptor(\.transactionDate, order: .reverse)],
                predicate: #Predicate { $0.accountID == accountID }
            )
            let mapped = try await store.transactions(query: query)
                .compactMap(FinanceKitMapping.transaction)
                .sorted { $0.transactionDate > $1.transactionDate }
            Log.logger.info("Read transactions snapshot: \(mapped.count, privacy: .public) transactions")
            return mapped
        } catch let error as FinanceDataError {
            throw error
        } catch let error as CancellationError {
            throw error
        } catch {
            throw await translate(error)
        }
    }

    public func transactionChangeChunks(accountID: UUID, since token: Data?) -> AsyncThrowingStream<
        WalletTransactionChunk, any Error
    > {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let start = try FinanceKitMapping.historyToken(from: token)
                    var chunkCount = 0
                    for try await changes in store.transactionHistory(
                        forAccountID: accountID, since: start, isMonitoring: false)
                    {
                        try Task.checkCancellation()
                        chunkCount += 1
                        continuation.yield(try FinanceKitMapping.transactionChunk(changes))
                    }
                    Log.logger.info("Read transaction chunks: \(chunkCount, privacy: .public) chunks")
                    continuation.finish()
                } catch let error as FinanceDataError {
                    continuation.finish(throwing: error)
                } catch let error as CancellationError {
                    continuation.finish(throwing: error)
                } catch {
                    continuation.finish(throwing: await translate(error))
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // FinanceKit has no "not authorized" error, so check the status when a read fails for an unmapped reason.
    private func translate(_ error: any Error) async -> any Error {
        if let mapped = FinanceKitMapping.dataError(for: error) {
            return mapped
        }
        if (try? await store.authorizationStatus()) != .authorized {
            return FinanceDataError.notAuthorized
        }
        Log.logger.error("FinanceKit read failed: \(String(describing: error), privacy: .public)")
        return error
    }
}
