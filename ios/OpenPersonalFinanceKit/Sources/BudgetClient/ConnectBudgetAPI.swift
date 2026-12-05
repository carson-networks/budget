import Connect
import Domain
import Foundation
import SwiftProtobuf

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
            return try message.accounts.map(BudgetAccount.init(wire:))
        case .failure(let error):
            throw BudgetAPIError(connectError: error)
        }
    }

    public func linkAccount(endpoint: URL, apiKey: String, link: AccountLink) async throws -> UUID {
        let client = makeClient(endpoint: endpoint)
        let response = await client.linkAccount(
            request: Financekit_V1_LinkAccountRequest(link: link),
            headers: Self.authHeaders(apiKey: apiKey)
        )
        switch response.result {
        case .success(let message):
            guard let accountID = UUID(uuidString: message.accountID) else {
                throw BudgetAPIError.other("Invalid account_id in LinkAccountResponse: \(message.accountID)")
            }
            return accountID
        case .failure(let error):
            throw BudgetAPIError(connectError: error)
        }
    }

    public func unlinkAccount(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws {
        let client = makeClient(endpoint: endpoint)
        let request = Financekit_V1_UnlinkAccountRequest.with {
            $0.financekitAccountID = financeKitAccountID.uuidString.lowercased()
        }
        let response = await client.unlinkAccount(
            request: request,
            headers: Self.authHeaders(apiKey: apiKey)
        )
        if case .failure(let error) = response.result {
            throw BudgetAPIError(connectError: error)
        }
    }

    public func pushChanges(
        endpoint: URL,
        apiKey: String,
        request: PushChangesRequest
    ) async throws -> PushChangesResult {
        let client = makeClient(endpoint: endpoint)
        let response = await client.pushChanges(
            request: Financekit_V1_PushChangesRequest(domain: request),
            headers: Self.authHeaders(apiKey: apiKey)
        )
        switch response.result {
        case .success(let message):
            return PushChangesResult(wire: message)
        case .failure(let error):
            throw BudgetAPIError(connectError: error)
        }
    }

    public func resetAccountSync(
        endpoint: URL,
        apiKey: String,
        financeKitAccountID: UUID
    ) async throws -> Int64 {
        let client = makeClient(endpoint: endpoint)
        let request = Financekit_V1_ResetAccountSyncRequest.with {
            $0.financekitAccountID = financeKitAccountID.uuidString.lowercased()
        }
        let response = await client.resetAccountSync(
            request: request,
            headers: Self.authHeaders(apiKey: apiKey)
        )
        switch response.result {
        case .success(let message):
            return message.syncVersion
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
