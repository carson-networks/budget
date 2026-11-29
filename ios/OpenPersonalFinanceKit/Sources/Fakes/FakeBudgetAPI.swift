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

    public struct LinkAccountCall: Equatable, Sendable {
        public let endpoint: URL
        public let apiKey: String
        public let link: AccountLink

        public init(endpoint: URL, apiKey: String, link: AccountLink) {
            self.endpoint = endpoint
            self.apiKey = apiKey
            self.link = link
        }
    }

    public struct UnlinkAccountCall: Equatable, Sendable {
        public let endpoint: URL
        public let apiKey: String
        public let financeKitAccountID: UUID

        public init(endpoint: URL, apiKey: String, financeKitAccountID: UUID) {
            self.endpoint = endpoint
            self.apiKey = apiKey
            self.financeKitAccountID = financeKitAccountID
        }
    }

    private var statusResult: Result<ServerStatus, BudgetAPIError>
    private var listAccountsResult: Result<[BudgetAccount], BudgetAPIError>
    private var linkAccountResult: Result<String, BudgetAPIError>
    private var unlinkAccountResult: Result<Void, BudgetAPIError>

    public private(set) var statusCalls: [StatusCall] = []
    public private(set) var listAccountsCalls: [StatusCall] = []
    public private(set) var linkAccountCalls: [LinkAccountCall] = []
    public private(set) var unlinkAccountCalls: [UnlinkAccountCall] = []

    public init(
        statusResult: Result<ServerStatus, BudgetAPIError> = .success(
            ServerStatus(keyName: "Test iPhone", serverVersion: "0.22.0")
        ),
        listAccountsResult: Result<[BudgetAccount], BudgetAPIError> = .success([]),
        linkAccountResult: Result<String, BudgetAPIError> = .success("account-1"),
        unlinkAccountResult: Result<Void, BudgetAPIError> = .success(())
    ) {
        self.statusResult = statusResult
        self.listAccountsResult = listAccountsResult
        self.linkAccountResult = linkAccountResult
        self.unlinkAccountResult = unlinkAccountResult
    }

    public func getStatus(endpoint: URL, apiKey: String) async throws -> ServerStatus {
        statusCalls.append(StatusCall(endpoint: endpoint, apiKey: apiKey))
        return try statusResult.get()
    }

    public func listAccounts(endpoint: URL, apiKey: String) async throws -> [BudgetAccount] {
        listAccountsCalls.append(StatusCall(endpoint: endpoint, apiKey: apiKey))
        return try listAccountsResult.get()
    }

    @discardableResult
    public func linkAccount(endpoint: URL, apiKey: String, link: AccountLink) async throws -> String {
        linkAccountCalls.append(LinkAccountCall(endpoint: endpoint, apiKey: apiKey, link: link))
        return try linkAccountResult.get()
    }

    public func unlinkAccount(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws {
        unlinkAccountCalls.append(
            UnlinkAccountCall(
                endpoint: endpoint,
                apiKey: apiKey,
                financeKitAccountID: financeKitAccountID
            )
        )
        try unlinkAccountResult.get()
    }

    public func setStatusResult(_ result: Result<ServerStatus, BudgetAPIError>) {
        statusResult = result
    }

    public func setListAccountsResult(_ result: Result<[BudgetAccount], BudgetAPIError>) {
        listAccountsResult = result
    }

    public func setLinkAccountResult(_ result: Result<String, BudgetAPIError>) {
        linkAccountResult = result
    }

    public func setUnlinkAccountResult(_ result: Result<Void, BudgetAPIError>) {
        unlinkAccountResult = result
    }
}
