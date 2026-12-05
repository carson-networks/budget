import Domain
import Foundation

public actor FakeFinanceDataSource: FinanceDataSource {
    private let storedAccounts: [WalletAccount]
    private let storedBalances: [UUID: WalletBalance]
    private let storedTransactions: [UUID: [WalletTransaction]]
    private let storedTransactionChunks: [UUID: [WalletTransactionChunk]]
    private let dataAvailable: Bool
    private var authorization: WalletAuthorization
    private let authorizationOnRequest: WalletAuthorization
    private var injectedError: FinanceDataError?
    private var injectedChunkError: FinanceDataError?

    package init(
        accounts: [WalletAccount] = [],
        balances: [UUID: WalletBalance] = [:],
        transactions: [UUID: [WalletTransaction]] = [:],
        transactionChunks: [UUID: [WalletTransactionChunk]] = [:],
        isDataAvailable: Bool = true,
        authorizationStatus: WalletAuthorization = .authorized,
        authorizationOnRequest: WalletAuthorization = .authorized
    ) {
        self.storedAccounts = accounts
        self.storedBalances = balances
        self.storedTransactions = transactions
        self.storedTransactionChunks = transactionChunks
        self.dataAvailable = isDataAvailable
        self.authorization = authorizationStatus
        self.authorizationOnRequest = authorizationOnRequest
    }

    public init(
        isDataAvailable: Bool = true,
        authorizationStatus: WalletAuthorization = .authorized,
        authorizationOnRequest: WalletAuthorization = .authorized
    ) {
        self.init(
            accounts: [],
            balances: [:],
            transactions: [:],
            transactionChunks: [:],
            isDataAvailable: isDataAvailable,
            authorizationStatus: authorizationStatus,
            authorizationOnRequest: authorizationOnRequest
        )
    }

    public static func sample(
        isDataAvailable: Bool = true,
        authorizationStatus: WalletAuthorization = .authorized,
        authorizationOnRequest: WalletAuthorization = .authorized
    ) -> FakeFinanceDataSource {
        FakeFinanceDataSource(
            accounts: WalletSample.accounts,
            balances: WalletSample.balances,
            transactions: WalletSample.transactions,
            transactionChunks: WalletSample.transactionChunks,
            isDataAvailable: isDataAvailable,
            authorizationStatus: authorizationStatus,
            authorizationOnRequest: authorizationOnRequest
        )
    }

    public nonisolated func isDataAvailable() -> Bool {
        dataAvailable
    }

    public func authorizationStatus() async throws -> WalletAuthorization {
        if let injectedError {
            throw injectedError
        }
        return authorization
    }

    public func requestAuthorization() async throws -> WalletAuthorization {
        if let injectedError {
            throw injectedError
        }
        if authorization == .notDetermined {
            authorization = authorizationOnRequest
        }
        return authorization
    }

    public func accounts() async throws -> [WalletAccount] {
        try verifyReadable()
        return storedAccounts
    }

    public func currentBalance(forAccountID accountID: UUID) async throws -> WalletBalance? {
        try verifyReadable()
        return storedBalances[accountID]
    }

    public func transactions(accountID: UUID) async throws -> [WalletTransaction] {
        try verifyReadable()
        return (storedTransactions[accountID] ?? []).sorted { $0.transactionDate > $1.transactionDate }
    }

    public nonisolated func transactionChangeChunks(
        accountID: UUID,
        since token: Data?
    ) -> AsyncThrowingStream<WalletTransactionChunk, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let chunks = try await self.chunks(for: accountID, since: token)
                    for chunk in chunks {
                        try Task.checkCancellation()
                        continuation.yield(chunk)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    package func setInjectedError(_ error: FinanceDataError?) {
        injectedError = error
    }

    package func setInjectedChunkError(_ error: FinanceDataError?) {
        injectedChunkError = error
    }

    private func chunks(for accountID: UUID, since token: Data?) throws -> [WalletTransactionChunk] {
        try verifyReadable()
        if let injectedChunkError {
            throw injectedChunkError
        }
        let all = storedTransactionChunks[accountID] ?? []
        return try FakeHistoryToken.streamChunks(all, stream: "transactions/\(accountID.uuidString)", since: token)
    }

    private func verifyReadable() throws {
        if let injectedError {
            throw injectedError
        }
        guard dataAvailable else {
            throw FinanceDataError.dataUnavailable
        }
        guard authorization == .authorized else {
            throw FinanceDataError.notAuthorized
        }
    }
}
