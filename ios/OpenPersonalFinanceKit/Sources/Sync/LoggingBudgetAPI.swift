import Domain
import Foundation
import os

package struct LoggingBudgetAPI: BudgetAPI {
    private let inner: any BudgetAPI
    private let callLog: any CallLogStoring

    package init(inner: any BudgetAPI, callLog: any CallLogStoring) {
        self.inner = inner
        self.callLog = callLog
    }

    package func getStatus(endpoint: URL, apiKey: String) async throws -> ServerStatus {
        try await logged(method: "GetStatus") {
            let status = try await inner.getStatus(endpoint: endpoint, apiKey: apiKey)
            return (status, status.serverVersion.isEmpty ? "ok" : status.serverVersion)
        }
    }

    package func listAccounts(endpoint: URL, apiKey: String) async throws -> [BudgetAccount] {
        try await logged(method: "ListAccounts") {
            let accounts = try await inner.listAccounts(endpoint: endpoint, apiKey: apiKey)
            return (accounts, "\(accounts.count) account(s)")
        }
    }

    package func linkAccount(endpoint: URL, apiKey: String, link: AccountLink) async throws -> UUID {
        try await logged(method: "LinkAccount") {
            let accountID = try await inner.linkAccount(endpoint: endpoint, apiKey: apiKey, link: link)
            return (accountID, link.takeOver ? "take over" : "linked")
        }
    }

    package func unlinkAccount(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws {
        try await logged(method: "UnlinkAccount") {
            try await inner.unlinkAccount(
                endpoint: endpoint, apiKey: apiKey, financeKitAccountID: financeKitAccountID)
            return ((), "unlinked")
        }
    }

    package func pushChanges(
        endpoint: URL,
        apiKey: String,
        request: PushChangesRequest
    ) async throws -> PushChangesResult {
        try await logged(method: "PushChanges") {
            let result = try await inner.pushChanges(endpoint: endpoint, apiKey: apiKey, request: request)
            return (
                result,
                "+\(result.inserted) ~\(result.updated) -\(result.deleted) =\(result.unchanged)"
            )
        }
    }

    package func resetAccountSync(
        endpoint: URL,
        apiKey: String,
        financeKitAccountID: UUID
    ) async throws -> Int64 {
        try await logged(method: "ResetAccountSync") {
            let syncVersion = try await inner.resetAccountSync(
                endpoint: endpoint, apiKey: apiKey, financeKitAccountID: financeKitAccountID)
            return (syncVersion, "reset (v\(syncVersion))")
        }
    }

    private func logged<T>(
        method: String,
        operation: () async throws -> (T, String)
    ) async throws -> T {
        let start = ContinuousClock.now
        do {
            let (value, summary) = try await operation()
            await record(method: method, since: start, outcome: .success, summary: summary)
            return value
        } catch let error as BudgetAPIError {
            let (outcome, summary) = Self.outcome(for: error)
            await record(method: method, since: start, outcome: outcome, summary: summary)
            throw error
        } catch {
            await record(method: method, since: start, outcome: .failed, summary: "failed")
            throw error
        }
    }

    private func record(
        method: String, since start: ContinuousClock.Instant, outcome: APICallEntry.Outcome, summary: String
    ) async {
        let elapsed = start.duration(to: .now)
        let ms = Int(elapsed.components.seconds) * 1000 + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
        let entry = APICallEntry(method: method, durationMs: max(0, ms), outcome: outcome, summary: summary)
        do {
            try await callLog.append(entry)
        } catch {
            Log.logger.warning("Failed to append API call log entry: \(String(describing: error), privacy: .public)")
        }
    }

    private static func outcome(for error: BudgetAPIError) -> (APICallEntry.Outcome, String) {
        switch error {
        case .unimplemented: (.unimplemented, "unimplemented")
        case .unauthenticated: (.unauthenticated, "unauthenticated")
        case .notFound: (.failed, "not found")
        case .failedPrecondition: (.failed, "failed precondition")
        case .aborted: (.failed, "aborted")
        case .invalidArgument: (.failed, "invalid argument")
        case .unreachable: (.unreachable, "unreachable")
        case .other: (.failed, "failed")
        }
    }
}
