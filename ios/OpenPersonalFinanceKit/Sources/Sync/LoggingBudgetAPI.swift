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
        let start = ContinuousClock.now
        do {
            let status = try await inner.getStatus(endpoint: endpoint, apiKey: apiKey)
            let summary = status.serverVersion.isEmpty ? "ok" : status.serverVersion
            await record(method: "GetStatus", since: start, outcome: .success, summary: summary)
            return status
        } catch let error as BudgetAPIError {
            let (outcome, summary) = Self.outcome(for: error)
            await record(method: "GetStatus", since: start, outcome: outcome, summary: summary)
            throw error
        } catch {
            await record(method: "GetStatus", since: start, outcome: .failed, summary: "failed")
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
        case .unreachable: (.unreachable, "unreachable")
        case .other: (.failed, "failed")
        }
    }
}
