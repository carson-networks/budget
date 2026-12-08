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

    public struct LinkCall: Equatable, Sendable {
        public let endpoint: URL
        public let apiKey: String
        public let link: AccountLink

        public init(endpoint: URL, apiKey: String, link: AccountLink) {
            self.endpoint = endpoint
            self.apiKey = apiKey
            self.link = link
        }
    }

    public struct UnlinkCall: Equatable, Sendable {
        public let endpoint: URL
        public let apiKey: String
        public let financeKitAccountID: UUID

        public init(endpoint: URL, apiKey: String, financeKitAccountID: UUID) {
            self.endpoint = endpoint
            self.apiKey = apiKey
            self.financeKitAccountID = financeKitAccountID
        }
    }

    public struct PushCall: Sendable {
        public let endpoint: URL
        public let apiKey: String
        public let request: PushChangesRequest

        public init(endpoint: URL, apiKey: String, request: PushChangesRequest) {
            self.endpoint = endpoint
            self.apiKey = apiKey
            self.request = request
        }
    }

    private var statusResult: Result<ServerStatus, BudgetAPIError>
    private var listAccountsResult: Result<[BudgetAccount], BudgetAPIError>
    private var linkAccountResult: Result<UUID, BudgetAPIError>
    private var unlinkAccountResult: Result<Void, BudgetAPIError>
    private var resetAccountSyncError: BudgetAPIError?
    private var pushChangesErrorQueue: [BudgetAPIError?] = []

    private var seededAccounts: [BudgetAccount]?
    private var syncStatesByFKID: [UUID: AccountSyncState] = [:]
    private var storedTransactionsByFKID: [UUID: [UUID: WalletTransaction]] = [:]

    public private(set) var statusCalls: [StatusCall] = []
    public private(set) var listAccountsCalls: [StatusCall] = []
    public private(set) var linkAccountCalls: [LinkCall] = []
    public private(set) var unlinkAccountCalls: [UnlinkCall] = []
    public private(set) var pushChangesCalls: [PushCall] = []
    public private(set) var resetAccountSyncCalls: [UnlinkCall] = []

    public init(
        statusResult: Result<ServerStatus, BudgetAPIError> = .success(
            ServerStatus(keyName: "Test iPhone", serverVersion: "0.26.0")
        ),
        listAccountsResult: Result<[BudgetAccount], BudgetAPIError> = .success([]),
        linkAccountResult: Result<UUID, BudgetAPIError> = .success(UUID()),
        unlinkAccountResult: Result<Void, BudgetAPIError> = .success(()),
        accounts: [BudgetAccount]? = nil
    ) {
        self.statusResult = statusResult
        self.listAccountsResult = listAccountsResult
        self.linkAccountResult = linkAccountResult
        self.unlinkAccountResult = unlinkAccountResult
        self.seededAccounts = accounts
        if let accounts {
            for account in accounts {
                for state in account.syncStates {
                    syncStatesByFKID[state.financeKitAccountID] = state
                }
                if account.syncStates.isEmpty {
                    for fkID in account.financeKitAccountIDs where syncStatesByFKID[fkID] == nil {
                        syncStatesByFKID[fkID] = AccountSyncState(financeKitAccountID: fkID)
                    }
                }
            }
        }
    }

    public func getStatus(endpoint: URL, apiKey: String) async throws -> ServerStatus {
        statusCalls.append(StatusCall(endpoint: endpoint, apiKey: apiKey))
        return try statusResult.get()
    }

    public func listAccounts(endpoint: URL, apiKey: String) async throws -> [BudgetAccount] {
        listAccountsCalls.append(StatusCall(endpoint: endpoint, apiKey: apiKey))
        if case .failure(let error) = listAccountsResult {
            throw error
        }
        guard let seededAccounts else {
            return try listAccountsResult.get()
        }
        return seededAccounts.map { account in
            let states = account.financeKitAccountIDs.compactMap { syncStatesByFKID[$0] }
            return BudgetAccount(
                id: account.id,
                name: account.name,
                type: account.type,
                subType: account.subType,
                balance: account.balance,
                creditLimit: account.creditLimit,
                lastSyncedAt: account.lastSyncedAt,
                financeKitAccountIDs: account.financeKitAccountIDs,
                ownerKeyName: account.ownerKeyName,
                ownedByCaller: account.ownedByCaller,
                syncStates: account.ownedByCaller ? states : []
            )
        }
    }

    public func linkAccount(endpoint: URL, apiKey: String, link: AccountLink) async throws -> UUID {
        linkAccountCalls.append(LinkCall(endpoint: endpoint, apiKey: apiKey, link: link))
        return try linkAccountResult.get()
    }

    public func unlinkAccount(endpoint: URL, apiKey: String, financeKitAccountID: UUID) async throws {
        unlinkAccountCalls.append(
            UnlinkCall(endpoint: endpoint, apiKey: apiKey, financeKitAccountID: financeKitAccountID))
        try unlinkAccountResult.get()
    }

    public func pushChanges(
        endpoint: URL,
        apiKey: String,
        request: PushChangesRequest
    ) async throws -> PushChangesResult {
        pushChangesCalls.append(PushCall(endpoint: endpoint, apiKey: apiKey, request: request))
        if !pushChangesErrorQueue.isEmpty, let error = pushChangesErrorQueue.removeFirst() {
            throw error
        }
        if request.upserted.count + request.deletedIDs.count > 500 {
            throw BudgetAPIError.invalidArgument
        }
        guard let state = syncStatesByFKID[request.financeKitAccountID] else {
            throw BudgetAPIError.notFound
        }
        if let expected = request.expectedSyncVersion, expected != state.syncVersion {
            throw BudgetAPIError.aborted
        }

        var accountTx = storedTransactionsByFKID[request.financeKitAccountID] ?? [:]
        var inserted = 0
        var updated = 0
        var deleted = 0
        var unchanged = 0
        for tx in request.upserted {
            if tx.status == .rejected {
                if accountTx.removeValue(forKey: tx.id) != nil {
                    deleted += 1
                }
                continue
            }
            if let existing = accountTx[tx.id] {
                if existing.amount != tx.amount
                    || existing.transactionDescription != tx.transactionDescription
                    || existing.merchantName != tx.merchantName
                    || existing.transactionDate != tx.transactionDate
                    || existing.status != tx.status
                {
                    accountTx[tx.id] = tx
                    updated += 1
                } else {
                    unchanged += 1
                }
            } else {
                accountTx[tx.id] = tx
                inserted += 1
            }
        }
        for id in request.deletedIDs where accountTx.removeValue(forKey: id) != nil {
            deleted += 1
        }
        if let presentIDs = request.reconcileTransactionIDs {
            let keep = Set(presentIDs)
            for id in Array(accountTx.keys) where !keep.contains(id) {
                accountTx.removeValue(forKey: id)
                deleted += 1
            }
        }
        storedTransactionsByFKID[request.financeKitAccountID] = accountTx

        let newVersion = state.syncVersion + 1
        let nextToken = request.nextTransactionToken ?? state.transactionToken
        let nextNeedsReconcile = request.reconcileTransactionIDs != nil ? false : state.needsReconcile
        syncStatesByFKID[request.financeKitAccountID] = AccountSyncState(
            financeKitAccountID: request.financeKitAccountID,
            transactionToken: nextToken,
            syncVersion: newVersion,
            needsReconcile: nextNeedsReconcile
        )
        return PushChangesResult(
            inserted: inserted,
            updated: updated,
            deleted: deleted,
            unchanged: unchanged,
            syncVersion: newVersion
        )
    }

    public func resetAccountSync(
        endpoint: URL,
        apiKey: String,
        financeKitAccountID: UUID
    ) async throws -> Int64 {
        resetAccountSyncCalls.append(
            UnlinkCall(endpoint: endpoint, apiKey: apiKey, financeKitAccountID: financeKitAccountID))
        if let resetAccountSyncError {
            throw resetAccountSyncError
        }
        guard let state = syncStatesByFKID[financeKitAccountID] else {
            throw BudgetAPIError.notFound
        }
        let newVersion = state.syncVersion + 1
        syncStatesByFKID[financeKitAccountID] = AccountSyncState(
            financeKitAccountID: financeKitAccountID,
            transactionToken: nil,
            syncVersion: newVersion,
            needsReconcile: true
        )
        return newVersion
    }

    public func syncState(for financeKitAccountID: UUID) -> AccountSyncState? {
        syncStatesByFKID[financeKitAccountID]
    }

    public func storedTransactions(for financeKitAccountID: UUID) -> [WalletTransaction] {
        Array((storedTransactionsByFKID[financeKitAccountID] ?? [:]).values)
    }

    public func setStatusResult(_ result: Result<ServerStatus, BudgetAPIError>) {
        statusResult = result
    }

    public func setListAccountsResult(_ result: Result<[BudgetAccount], BudgetAPIError>) {
        listAccountsResult = result
    }

    public func setLinkAccountResult(_ result: Result<UUID, BudgetAPIError>) {
        linkAccountResult = result
    }

    public func setUnlinkAccountResult(_ result: Result<Void, BudgetAPIError>) {
        unlinkAccountResult = result
    }

    public func setResetAccountSyncError(_ error: BudgetAPIError?) {
        resetAccountSyncError = error
    }

    public func queuePushChangesErrors(_ errors: [BudgetAPIError?]) {
        pushChangesErrorQueue = errors
    }
}
