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

    public func listAccounts(endpoint: URL, apiKey: String) async throws -> [BudgetAccount] {
        let client = makeClient(endpoint: endpoint)
        let response = await client.listAccounts(
            request: Financekit_V1_ListAccountsRequest(),
            headers: Self.authHeaders(apiKey: apiKey)
        )
        switch response.result {
        case .success(let message):
            return message.accounts.map(BudgetAccount.init(wire:))
        case .failure(let error):
            throw BudgetAPIError(connectError: error)
        }
    }

    @discardableResult
    public func linkAccount(endpoint: URL, apiKey: String, link: AccountLink) async throws -> String {
        let client = makeClient(endpoint: endpoint)
        let response = await client.linkAccount(
            request: link.wireRequest,
            headers: Self.authHeaders(apiKey: apiKey)
        )
        switch response.result {
        case .success(let message):
            return message.accountID
        case .failure(let error):
            throw BudgetAPIError(connectError: error)
        }
    }

    public func unlinkAccount(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws {
        let client = makeClient(endpoint: endpoint)
        var request = Financekit_V1_UnlinkAccountRequest()
        request.financekitAccountID = financeKitAccountID.uuidString.lowercased()
        let response = await client.unlinkAccount(
            request: request,
            headers: Self.authHeaders(apiKey: apiKey)
        )
        switch response.result {
        case .success:
            return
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
