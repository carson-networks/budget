import Foundation

public protocol FinanceDataSource: Sendable {
    func isDataAvailable() -> Bool
    func authorizationStatus() async throws -> WalletAuthorization
    func requestAuthorization() async throws -> WalletAuthorization
    func accounts() async throws -> [WalletAccount]
    func currentBalance(forAccountID accountID: UUID) async throws -> WalletBalance?
    func transactions(accountID: UUID) async throws -> [WalletTransaction]
    func transactionChangeChunks(accountID: UUID, since token: Data?) -> AsyncThrowingStream<
        WalletTransactionChunk, any Error
    >
}
