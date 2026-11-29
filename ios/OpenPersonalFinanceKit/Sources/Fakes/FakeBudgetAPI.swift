import Domain
import Foundation

public actor FakeBudgetAPI: BudgetAPI {
    public struct StatusCall: Equatable, Sendable {
        public let endpoint: URL
        public let apiKey: String

        public init(endpoint: URL, apiKey: String) {
            self.endpoint = endpoint
            self.apiKey = apiKey
        }
    }

    private var statusResult: Result<ServerStatus, BudgetAPIError>
    public private(set) var statusCalls: [StatusCall] = []

    public init(
        statusResult: Result<ServerStatus, BudgetAPIError> = .success(
            ServerStatus(keyName: "Test iPhone", serverVersion: "0.22.0")
        )
    ) {
        self.statusResult = statusResult
    }

    public func getStatus(endpoint: URL, apiKey: String) async throws -> ServerStatus {
        statusCalls.append(StatusCall(endpoint: endpoint, apiKey: apiKey))
        return try statusResult.get()
    }

    public func setStatusResult(_ result: Result<ServerStatus, BudgetAPIError>) {
        statusResult = result
    }
}
