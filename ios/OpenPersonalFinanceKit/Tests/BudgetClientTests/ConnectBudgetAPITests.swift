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
            case .notFound:
                .notFound
            case .failedPrecondition:
                .failedPrecondition
            case .aborted:
                .aborted
            case .invalidArgument:
                .invalidArgument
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

    @Test("ListAccounts decodes LinkedAccount and sync_states")
    func listAccountsDecodesSyncStates() async throws {
        let accountID = UUID()
        let fkID = UUID()
        let responseJSON = Data(
            """
            {
              "accounts": [
                {
                  "account": {
                    "id": "\(accountID.uuidString.lowercased())",
                    "name": "Apple Card",
                    "type": "ACCOUNT_TYPE_CREDIT_CARDS",
                    "subType": "apple_card",
                    "balance": "73.75",
                    "creditLimit": "10000",
                    "lastSyncedAt": "2026-04-01T12:00:00Z",
                    "integration": "ACCOUNT_INTEGRATION_FINANCEKIT"
                  },
                  "financekitAccountIds": ["\(fkID.uuidString.lowercased())"],
                  "ownerKeyName": "Carson's iPhone",
                  "ownedByCaller": true,
                  "syncStates": [
                    {
                      "financekitAccountId": "\(fkID.uuidString.lowercased())",
                      "transactionToken": "dG9rZW4=",
                      "syncVersion": "4",
                      "needsReconcile": true
                    }
                  ]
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

        #expect(accounts.count == 1)
        let account = try #require(accounts.first)
        #expect(account.id == accountID)
        #expect(account.name == "Apple Card")
        #expect(account.type == .creditCards)
        #expect(account.subType == "apple_card")
        #expect(account.balance == Decimal(string: "73.75"))
        #expect(account.creditLimit == Decimal(10_000))
        #expect(account.lastSyncedAt == Date(timeIntervalSince1970: 1_775_044_800))
        #expect(account.financeKitAccountIDs == [fkID])
        #expect(account.ownerKeyName == "Carson's iPhone")
        #expect(account.ownedByCaller)
        #expect(
            account.syncStates == [
                AccountSyncState(
                    financeKitAccountID: fkID,
                    transactionToken: Data("token".utf8),
                    syncVersion: 4,
                    needsReconcile: true
                )
            ])
    }

    @Test("LinkAccount sends NewAccount or existingAccountId and decodes account_id")
    func linkAccountRequestsAndResponse() async throws {
        let fkID = UUID()
        let createdID = UUID()
        let existingID = UUID()
        let responseJSON = Data(#"{"accountId":"\#(createdID.uuidString.lowercased())"}"#.utf8)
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
        let endpoint = try Self.makeEndpoint()

        let returnedID = try await api.linkAccount(
            endpoint: endpoint,
            apiKey: "test-key",
            link: AccountLink(
                financeKitAccountID: fkID,
                target: .newAccount(
                    AccountLink.NewAccount(
                        name: "Apple Card",
                        type: .creditCards,
                        subType: .appleCard,
                        currencyCode: "USD",
                        institutionName: "Apple"
                    )
                )
            )
        )
        #expect(returnedID == createdID)

        _ = try await api.linkAccount(
            endpoint: endpoint,
            apiKey: "test-key",
            link: AccountLink(
                financeKitAccountID: fkID,
                target: .existingAccount(existingID),
                takeOver: true
            )
        )

        #expect(stub.requests.count == 2)
        let firstBody =
            try JSONSerialization.jsonObject(
                with: try #require(stub.requests[0].message)) as? [String: Any]
        #expect(firstBody?["financekitAccountId"] as? String == fkID.uuidString.lowercased())
        let newAccount = firstBody?["newAccount"] as? [String: Any]
        #expect(newAccount?["name"] as? String == "Apple Card")
        #expect(newAccount?["type"] as? String == "ACCOUNT_TYPE_CREDIT_CARDS")
        #expect(newAccount?["subType"] as? String == "Credit Card")
        #expect(newAccount?["currencyCode"] as? String == "USD")
        #expect(newAccount?["institutionName"] as? String == "Apple")

        let secondBody =
            try JSONSerialization.jsonObject(
                with: try #require(stub.requests[1].message)) as? [String: Any]
        #expect(secondBody?["existingAccountId"] as? String == existingID.uuidString.lowercased())
        #expect(secondBody?["takeOver"] as? Bool == true)
    }

    @Test("UnlinkAccount sends financekitAccountId")
    func unlinkAccountRequest() async throws {
        let fkID = UUID()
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

        try await api.unlinkAccount(endpoint: Self.makeEndpoint(), apiKey: "test-key", financeKitAccountID: fkID)

        let request = try #require(stub.requests.first)
        #expect(
            request.url.absoluteString == "https://budget.example.com/api/financekit.v1.FinanceKitService/UnlinkAccount"
        )
        let body = try JSONSerialization.jsonObject(with: try #require(request.message)) as? [String: Any]
        #expect(body?["financekitAccountId"] as? String == fkID.uuidString.lowercased())
    }

    @Test("PushChanges sends unsigned decimals, timestamps, version, token and decodes PushChangesResult")
    func pushChangesRequestAndResponse() async throws {
        let fkID = UUID()
        let txID = UUID()
        let deletedID = UUID()
        let txDate = Date(timeIntervalSince1970: 1_775_044_800)
        let postedDate = Date(timeIntervalSince1970: 1_775_131_200)
        let token = Data("chunk-1".utf8)
        let responseJSON = Data(
            #"{"inserted":1,"updated":0,"deleted":1,"unchanged":2,"syncVersion":"7"}"#.utf8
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

        let tx = WalletTransaction(
            id: txID,
            accountID: fkID,
            amount: Decimal(string: "-84.25", locale: Locale(identifier: "en_US_POSIX"))!,
            currencyCode: "USD",
            creditDebitIndicator: .credit,
            transactionDescription: "TRADER JOES #104",
            originalTransactionDescription: "TRADER JOES #104",
            merchantName: "Trader Joe's",
            merchantCategoryCode: 5411,
            transactionType: .pointOfSale,
            status: .booked,
            transactionDate: txDate,
            postedDate: postedDate
        )
        let result = try await api.pushChanges(
            endpoint: Self.makeEndpoint(),
            apiKey: "test-key",
            request: PushChangesRequest(
                financeKitAccountID: fkID,
                upserted: [tx],
                deletedIDs: [deletedID],
                expectedSyncVersion: 6,
                nextTransactionToken: token
            )
        )

        #expect(result == PushChangesResult(inserted: 1, updated: 0, deleted: 1, unchanged: 2, syncVersion: 7))

        let request = try #require(stub.requests.first)
        #expect(
            request.url.absoluteString == "https://budget.example.com/api/financekit.v1.FinanceKitService/PushChanges"
        )
        let body = try JSONSerialization.jsonObject(with: try #require(request.message)) as? [String: Any]
        #expect(body?["financekitAccountId"] as? String == fkID.uuidString.lowercased())
        #expect(body?["expectedSyncVersion"] as? String == "6")
        #expect(body?["nextTransactionToken"] as? String == token.base64EncodedString())
        #expect(body?["deletedTransactionIds"] as? [String] == [deletedID.uuidString.lowercased()])

        let upserted = try #require(body?["upsertedTransactions"] as? [[String: Any]])
        #expect(upserted.count == 1)
        let wireTx = try #require(upserted.first)
        #expect(wireTx["id"] as? String == txID.uuidString.lowercased())
        #expect(wireTx["amount"] as? String == "84.25")
        #expect(wireTx["isCredit"] as? Bool == true)
        #expect(wireTx["description"] as? String == "TRADER JOES #104")
        #expect(wireTx["merchantName"] as? String == "Trader Joe's")
        #expect(wireTx["merchantCategoryCode"] as? Int == 5411)
        #expect(wireTx["transactionDate"] as? String == "2026-04-01T12:00:00Z")
        #expect(wireTx["postedDate"] as? String == "2026-04-02T12:00:00Z")
        #expect(wireTx["status"] as? String == "TRANSACTION_STATUS_BOOKED")
    }

    @Test("PushChanges encodes balance_snapshot, credit_limit, and reconcile")
    func pushChangesEncodesBalanceCreditLimitAndReconcile() async throws {
        let fkID = UUID()
        let keepID = UUID()
        let availableDate = Date(timeIntervalSince1970: 1_775_044_800)
        let bookedDate = Date(timeIntervalSince1970: 1_775_131_200)
        let stub = StubHTTPClient(
            response: HTTPResponse(
                code: .ok,
                headers: ["content-type": ["application/json"]],
                message: Data(#"{"inserted":0,"updated":0,"deleted":2,"unchanged":0,"syncVersion":"10"}"#.utf8),
                trailers: [:],
                error: nil,
                tracingInfo: .init(httpStatus: 200)
            )
        )
        let api = ConnectBudgetAPI(httpClient: stub)

        let balance = WalletBalance(
            id: UUID(),
            accountID: fkID,
            currencyCode: "USD",
            available: WalletBalance.Entry(
                amount: Decimal(string: "9500.00", locale: Locale(identifier: "en_US_POSIX"))!,
                creditDebitIndicator: .credit,
                asOfDate: availableDate
            ),
            booked: WalletBalance.Entry(
                amount: Decimal(string: "500.00", locale: Locale(identifier: "en_US_POSIX"))!,
                creditDebitIndicator: .debit,
                asOfDate: bookedDate
            )
        )
        let result = try await api.pushChanges(
            endpoint: Self.makeEndpoint(),
            apiKey: "test-key",
            request: PushChangesRequest(
                financeKitAccountID: fkID,
                expectedSyncVersion: 9,
                balanceSnapshot: balance,
                creditLimit: Decimal(string: "10000.00", locale: Locale(identifier: "en_US_POSIX"))!,
                reconcileTransactionIDs: [keepID]
            )
        )

        #expect(result == PushChangesResult(inserted: 0, updated: 0, deleted: 2, unchanged: 0, syncVersion: 10))
        let request = try #require(stub.requests.first)
        let body = try JSONSerialization.jsonObject(with: try #require(request.message)) as? [String: Any]
        #expect(body?["creditLimit"] as? String == "10000")

        let snapshot = try #require(body?["balanceSnapshot"] as? [String: Any])
        let available = try #require(snapshot["available"] as? [String: Any])
        #expect(available["amount"] as? String == "9500")
        #expect(available["isCredit"] as? Bool == true)
        #expect(available["asOf"] as? String == "2026-04-01T12:00:00Z")

        let booked = try #require(snapshot["booked"] as? [String: Any])
        #expect(booked["amount"] as? String == "500")
        #expect(booked["isCredit"] == nil || booked["isCredit"] as? Bool == false)
        #expect(booked["asOf"] as? String == "2026-04-02T12:00:00Z")

        let reconcile = try #require(body?["reconcile"] as? [String: Any])
        #expect(reconcile["presentTransactionIds"] as? [String] == [keepID.uuidString.lowercased()])
    }

    @Test("ResetAccountSync sends financekitAccountId and decodes syncVersion")
    func resetAccountSyncRequestAndResponse() async throws {
        let fkID = UUID()
        let stub = StubHTTPClient(
            response: HTTPResponse(
                code: .ok,
                headers: ["content-type": ["application/json"]],
                message: Data(#"{"syncVersion":"9"}"#.utf8),
                trailers: [:],
                error: nil,
                tracingInfo: .init(httpStatus: 200)
            )
        )
        let api = ConnectBudgetAPI(httpClient: stub)

        let syncVersion = try await api.resetAccountSync(
            endpoint: Self.makeEndpoint(),
            apiKey: "test-key",
            financeKitAccountID: fkID
        )

        #expect(syncVersion == 9)
        let request = try #require(stub.requests.first)
        #expect(
            request.url.absoluteString
                == "https://budget.example.com/api/financekit.v1.FinanceKitService/ResetAccountSync"
        )
        let body = try JSONSerialization.jsonObject(with: try #require(request.message)) as? [String: Any]
        #expect(body?["financekitAccountId"] as? String == fkID.uuidString.lowercased())
    }

    @Test("PushChanges preserves exact UTC instant for late-night transactions")
    func pushChangesPreservesMidnightInstant() async throws {
        let fkID = UUID()
        let txID = UUID()
        // 2026-11-30 23:55:00-06:00 == 2026-12-01T05:55:00Z
        var components = DateComponents()
        components.year = 2026
        components.month = 11
        components.day = 30
        components.hour = 23
        components.minute = 55
        components.second = 0
        components.timeZone = TimeZone(secondsFromGMT: -6 * 3600)
        let localLateNight = try #require(Calendar(identifier: .gregorian).date(from: components))

        let stub = StubHTTPClient(
            response: HTTPResponse(
                code: .ok,
                headers: ["content-type": ["application/json"]],
                message: Data(#"{"inserted":1,"updated":0,"deleted":0,"unchanged":0,"syncVersion":"1"}"#.utf8),
                trailers: [:],
                error: nil,
                tracingInfo: .init(httpStatus: 200)
            )
        )
        let api = ConnectBudgetAPI(httpClient: stub)

        _ = try await api.pushChanges(
            endpoint: Self.makeEndpoint(),
            apiKey: "test-key",
            request: PushChangesRequest(
                financeKitAccountID: fkID,
                upserted: [
                    WalletTransaction(
                        id: txID,
                        accountID: fkID,
                        amount: Decimal(string: "9.99")!,
                        currencyCode: "USD",
                        creditDebitIndicator: .debit,
                        transactionDescription: "Late Night",
                        originalTransactionDescription: "Late Night",
                        transactionType: .pointOfSale,
                        status: .booked,
                        transactionDate: localLateNight
                    )
                ]
            )
        )

        let request = try #require(stub.requests.first)
        let body = try JSONSerialization.jsonObject(with: try #require(request.message)) as? [String: Any]
        let upserted = try #require(body?["upsertedTransactions"] as? [[String: Any]])
        #expect(upserted.first?["transactionDate"] as? String == "2026-12-01T05:55:00Z")
    }

    private func headerValue(named name: String, in headers: Headers) -> String? {
        headers.first { $0.key.lowercased() == name.lowercased() }?.value.first
    }
}
