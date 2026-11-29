import Connect
import Domain
import Foundation

public struct ConnectBudgetAPI: BudgetAPI, Sendable {
    private let httpClient: any HTTPClientInterface
    private let timeout: TimeInterval

    public init(timeout: TimeInterval = 30) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.init(
            httpClient: URLSessionHTTPClient(configuration: configuration),
            timeout: timeout
        )
    }

    init(httpClient: any HTTPClientInterface, timeout: TimeInterval = 30) {
        self.httpClient = httpClient
        self.timeout = timeout
    }

    public func getStatus(endpoint: URL, apiKey: String) async throws -> ServerStatus {
        let client = makeClient(endpoint: endpoint)
        let response = await client.getStatus(
            request: Financekit_V1_GetStatusRequest(),
            headers: Self.authHeaders(apiKey: apiKey)
        )
        switch response.result {
        case .success(let message):
            return ServerStatus(wire: message)
        case .failure(let error):
            throw BudgetAPIError(connectError: error)
        }
    }

    private func makeClient(endpoint: URL) -> Financekit_V1_FinanceKitServiceClient {
        let config = ProtocolClientConfig(
            host: Self.hostString(for: endpoint),
            networkProtocol: .connect,
            codec: JSONCodec(),
            timeout: timeout
        )
        return Financekit_V1_FinanceKitServiceClient(
            client: ProtocolClient(httpClient: httpClient, config: config)
        )
    }

    private static func hostString(for endpoint: URL) -> String {
        var value = endpoint.absoluteString
        while value.hasSuffix("/") {
            value.removeLast()
        }
        return value
    }

    private static func authHeaders(apiKey: String) -> Headers {
        ["Authorization": ["Bearer \(apiKey)"]]
    }
}
