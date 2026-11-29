import Connect
import Domain
import Foundation
import Testing

@testable import BudgetClient

@Suite("ConnectBudgetAPI")
struct ConnectBudgetAPITests {
    private static func makeEndpoint() throws -> URL {
        try #require(URL(string: "https://budget.example.com/api/"))
    }

    @Test("GetStatus sends bearer auth, JSON body, timeout and decodes ServerStatus")
    func getStatusRequestAndResponse() async throws {
        let responseJSON = Data(#"{"keyName":"Carson's iPhone","serverVersion":"0.22.0"}"#.utf8)
        let stub = StubHTTPClient(
            response: HTTPResponse(
                code: .ok,
                headers: ["content-type": ["application/json"]],
                message: responseJSON,
                trailers: [:],
                error: nil,
                tracingInfo: .init(httpStatus: 200)
            )
        )
        let api = ConnectBudgetAPI(httpClient: stub, timeout: 15)

        let status = try await api.getStatus(endpoint: Self.makeEndpoint(), apiKey: "test-secret-key")

        #expect(status == ServerStatus(keyName: "Carson's iPhone", serverVersion: "0.22.0"))

        let request = try #require(stub.requests.first)
        #expect(stub.requests.count == 1)
        #expect(
            request.url.absoluteString == "https://budget.example.com/api/financekit.v1.FinanceKitService/GetStatus")
        #expect(request.method == .post)
        #expect(headerValue(named: "authorization", in: request.headers) == "Bearer test-secret-key")
        #expect(headerValue(named: "content-type", in: request.headers) == "application/json")
        #expect(headerValue(named: "connect-timeout-ms", in: request.headers) == "15000")
        #expect(request.message == Data("{}".utf8))
    }

    @Test(
        "Connect error codes map to BudgetAPIError",
        arguments: Code.allCases.filter { $0 != .ok }
    )
    func connectErrorMapping(code: Code) async throws {
        let body = Data(#"{"code":"\#(code.name)","message":"server said no"}"#.utf8)
        let stub = StubHTTPClient(
            response: HTTPResponse(
                code: code,
                headers: ["content-type": ["application/json"]],
                message: body,
                trailers: [:],
                error: nil,
                tracingInfo: .init(httpStatus: 500)
            )
        )
        let api = ConnectBudgetAPI(httpClient: stub)

        let expected: BudgetAPIError =
            switch code {
            case .unauthenticated:
                .unauthenticated
            case .unimplemented:
                .unimplemented
            case .failedPrecondition:
                .failedPrecondition("server said no")
            case .unavailable, .deadlineExceeded:
                .unreachable("server said no")
            default:
                .other("server said no")
            }

        let endpoint = try Self.makeEndpoint()
        await #expect(throws: expected) {
            try await api.getStatus(endpoint: endpoint, apiKey: "test-key")
        }
    }

    @Test("Transport URLError maps to unreachable even when Connect code is unknown")
    func tlsURLErrorMapsToUnreachable() async throws {
        let urlError = URLError(.serverCertificateUntrusted)
        let stub = StubHTTPClient(
            response: HTTPResponse(
                code: .unknown,
                headers: [:],
                message: nil,
                trailers: [:],
                error: ConnectError(
                    code: .unknown,
                    message: "TLS handshake failed",
                    exception: urlError
                ),
                tracingInfo: nil
            )
        )
        let api = ConnectBudgetAPI(httpClient: stub)

        let endpoint = try Self.makeEndpoint()
        await #expect(throws: BudgetAPIError.unreachable("TLS handshake failed")) {
            try await api.getStatus(endpoint: endpoint, apiKey: "test-key")
        }
    }

    @Test("Cancelled URLError maps to other rather than unreachable")
    func cancelledURLErrorMapsToOther() async throws {
        let urlError = URLError(.cancelled)
        let stub = StubHTTPClient(
            response: HTTPResponse(
                code: .canceled,
                headers: [:],
                message: nil,
                trailers: [:],
                error: ConnectError(
                    code: .canceled,
                    message: "cancelled",
                    exception: urlError
                ),
                tracingInfo: nil
            )
        )
        let api = ConnectBudgetAPI(httpClient: stub)

        let endpoint = try Self.makeEndpoint()
        await #expect(throws: BudgetAPIError.other("cancelled")) {
            try await api.getStatus(endpoint: endpoint, apiKey: "test-key")
        }
    }

    @Test("ListAccounts sends empty JSON body and decodes linked accounts")
    func listAccountsRequestAndResponse() async throws {
        let fkID = try #require(UUID(uuidString: "11111111-1111-1111-1111-111111111111"))
        let responseJSON = Data(
            """
            {
              "accounts": [
                {
                  "account": {
                    "id": "acct-1",
                    "name": "Apple Card",
                    "type": "ACCOUNT_TYPE_CREDIT_CARDS",
                    "subType": "apple_card"
                  },
                  "financekitAccountIds": ["11111111-1111-1111-1111-111111111111"],
                  "ownerKeyName": "Carson's iPhone",
                  "ownedByCaller": true
                }
              ]
            }
            """.utf8
        )
        let stub = StubHTTPClient(
            response: HTTPResponse(
                code: .ok,
                headers: ["content-type": ["application/json"]],
                message: responseJSON,
                trailers: [:],
                error: nil,
                tracingInfo: .init(httpStatus: 200)
            )
        )
        let api = ConnectBudgetAPI(httpClient: stub)

        let accounts = try await api.listAccounts(endpoint: Self.makeEndpoint(), apiKey: "test-key")

        #expect(
            accounts == [
                BudgetAccount(
                    id: "acct-1",
                    name: "Apple Card",
                    type: .creditCards,
                    subType: "apple_card",
                    financeKitAccountIDs: [fkID],
                    ownerKeyName: "Carson's iPhone",
                    ownedByCaller: true
                )
            ]
        )

        let request = try #require(stub.requests.first)
        #expect(
            request.url.absoluteString
                == "https://budget.example.com/api/financekit.v1.FinanceKitService/ListAccounts"
        )
        #expect(headerValue(named: "authorization", in: request.headers) == "Bearer test-key")
        #expect(request.message == Data("{}".utf8))
    }

    @Test("LinkAccount with new account encodes JSON body and decodes account ID")
    func linkNewAccountRequestAndResponse() async throws {
        let fkID = try #require(UUID(uuidString: "22222222-2222-2222-2222-222222222222"))
        let stub = StubHTTPClient(
            response: HTTPResponse(
                code: .ok,
                headers: ["content-type": ["application/json"]],
                message: Data(#"{"accountId":"acct-new"}"#.utf8),
                trailers: [:],
                error: nil,
                tracingInfo: .init(httpStatus: 200)
            )
        )
        let api = ConnectBudgetAPI(httpClient: stub)
        let link = AccountLink(
            financeKitAccountID: fkID,
            target: .new(
                AccountLink.NewAccount(
                    name: "Apple Savings",
                    type: .cash,
                    subType: .appleSavings,
                    currencyCode: "USD",
                    institutionName: "Apple"
                )
            )
        )

        let accountID = try await api.linkAccount(
            endpoint: Self.makeEndpoint(),
            apiKey: "test-key",
            link: link
        )

        #expect(accountID == "acct-new")
        let request = try #require(stub.requests.first)
        #expect(
            request.url.absoluteString
                == "https://budget.example.com/api/financekit.v1.FinanceKitService/LinkAccount"
        )
        let body = try #require(request.message)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["financekitAccountId"] as? String == "22222222-2222-2222-2222-222222222222")
        let newAccount = try #require(json["newAccount"] as? [String: Any])
        #expect(newAccount["name"] as? String == "Apple Savings")
        #expect(newAccount["type"] as? String == "ACCOUNT_TYPE_CASH")
        #expect(newAccount["subType"] as? String == "apple_savings")
        #expect(newAccount["currencyCode"] as? String == "USD")
        #expect(newAccount["institutionName"] as? String == "Apple")
    }

    @Test("LinkAccount with existing account and takeOver encodes JSON body")
    func linkExistingAccountRequest() async throws {
        let fkID = try #require(UUID(uuidString: "33333333-3333-3333-3333-333333333333"))
        let stub = StubHTTPClient(
            response: HTTPResponse(
                code: .ok,
                headers: ["content-type": ["application/json"]],
                message: Data(#"{"accountId":"acct-existing"}"#.utf8),
                trailers: [:],
                error: nil,
                tracingInfo: .init(httpStatus: 200)
            )
        )
        let api = ConnectBudgetAPI(httpClient: stub)
        let link = AccountLink(
            financeKitAccountID: fkID,
            target: .existing(accountID: "acct-existing"),
            takeOver: true
        )

        let accountID = try await api.linkAccount(
            endpoint: Self.makeEndpoint(),
            apiKey: "test-key",
            link: link
        )

        #expect(accountID == "acct-existing")
        let request = try #require(stub.requests.first)
        let body = try #require(request.message)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["financekitAccountId"] as? String == "33333333-3333-3333-3333-333333333333")
        #expect(json["existingAccountId"] as? String == "acct-existing")
        #expect(json["takeOver"] as? Bool == true)
    }

    @Test("UnlinkAccount sends financekitAccountId in JSON body")
    func unlinkAccountRequest() async throws {
        let fkID = try #require(UUID(uuidString: "44444444-4444-4444-4444-444444444444"))
        let stub = StubHTTPClient(
            response: HTTPResponse(
                code: .ok,
                headers: ["content-type": ["application/json"]],
                message: Data("{}".utf8),
                trailers: [:],
                error: nil,
                tracingInfo: .init(httpStatus: 200)
            )
        )
        let api = ConnectBudgetAPI(httpClient: stub)

        try await api.unlinkAccount(
            endpoint: Self.makeEndpoint(),
            apiKey: "test-key",
            financeKitAccountID: fkID
        )

        let request = try #require(stub.requests.first)
        #expect(
            request.url.absoluteString
                == "https://budget.example.com/api/financekit.v1.FinanceKitService/UnlinkAccount"
        )
        let body = try #require(request.message)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["financekitAccountId"] as? String == "44444444-4444-4444-4444-444444444444")
    }

    private func headerValue(named name: String, in headers: Headers) -> String? {
        headers.first { $0.key.lowercased() == name.lowercased() }?.value.first
    }
}
