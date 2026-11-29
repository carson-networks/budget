import Domain
import Foundation

public actor FakeAccountLinker: AccountLinking {
    private var snapshotResult: Result<LinkedAccountsSnapshot, any Error>
    private var linkResult: Result<String, any Error>
    private var unlinkResult: Result<Void, any Error>

    package private(set) var linkCalls: [AccountLink] = []
    package private(set) var unlinkCalls: [UUID] = []

    public init(
        snapshot: LinkedAccountsSnapshot = LinkedAccountsSnapshot(serverAccounts: []),
        linkResult: Result<String, any Error> = .success("account-1"),
        unlinkResult: Result<Void, any Error> = .success(())
    ) {
        snapshotResult = .success(snapshot)
        self.linkResult = linkResult
        self.unlinkResult = unlinkResult
    }

    public static func sampleAccounts() -> [WalletAccount] {
        (try? FixtureFiles.load(named: "sample"))?.accounts.flatMap(\.inserted) ?? []
    }

    public static func sample() -> FakeAccountLinker {
        let first = sampleAccounts().first
        let linked: [BudgetAccount] =
            if let first {
                [
                    BudgetAccount(
                        id: "budget-card-1",
                        name: first.displayName,
                        type: first.kind.budgetAccountType,
                        subType: "apple_card",
                        financeKitAccountIDs: [first.id],
                        ownerKeyName: "Carson's iPhone",
                        ownedByCaller: true
                    )
                ]
            } else {
                []
            }
        return FakeAccountLinker(snapshot: LinkedAccountsSnapshot(serverAccounts: linked))
    }

    public func loadAccounts() throws -> LinkedAccountsSnapshot {
        try snapshotResult.get()
    }

    @discardableResult
    public func linkAccount(_ link: AccountLink) throws -> String {
        linkCalls.append(link)
        return try linkResult.get()
    }

    public func unlinkAccount(financeKitAccountID: UUID) throws {
        unlinkCalls.append(financeKitAccountID)
        try unlinkResult.get()
    }

    package func setSnapshotResult(_ result: Result<LinkedAccountsSnapshot, any Error>) {
        snapshotResult = result
    }

    package func setLinkResult(_ result: Result<String, any Error>) {
        linkResult = result
    }

    package func setUnlinkResult(_ result: Result<Void, any Error>) {
        unlinkResult = result
    }
}
