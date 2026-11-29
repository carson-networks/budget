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

    private func headerValue(named name: String, in headers: Headers) -> String? {
        headers.first { $0.key.lowercased() == name.lowercased() }?.value.first
    }
}
