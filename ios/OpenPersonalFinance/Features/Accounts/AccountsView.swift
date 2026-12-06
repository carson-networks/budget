import Domain
import Fakes
import Features
import SwiftUI

struct AccountsView: View {
    @Environment(AccountsModel.self) private var model
    @Environment(SyncStatusModel.self) private var syncStatus
    @Environment(\.openURL) private var openURL
    let makeAccountDetailModel: (UUID) -> AccountDetailModel
    @State private var addingWalletAccount: WalletAccount?
    @State private var pendingTakeOver: (wallet: WalletAccount, budget: BudgetAccount)?
    @State private var pendingUnlinkID: UUID?

    var body: some View {
        List {
            if let banner = syncStatus.banner {
                Section {
                    SyncBannerView(banner: banner)
                }
            } else if model.showsStaleSyncBanner {
                Section {
                    StaleSyncBannerView()
                }
            }
            if let failure = model.failure {
                Section {
                    ContentUnavailableView {
                        Label(Self.failureTitle(for: failure), systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(Self.failureMessage(for: failure))
                    } actions: {
                        if failure == .notAuthorized, let settingsURL = URL(string: UIApplication.openSettingsURLString)
                        {
                            Button("Open Settings") {
                                openURL(settingsURL)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
            } else if model.rows.isEmpty && !model.isLoading {
                Section {
                    ContentUnavailableView(
                        "No Wallet Accounts",
                        systemImage: "creditcard",
                        description: Text("Share an Apple Card, Apple Cash, or Savings account in Wallet access.")
                    )
                }
            } else {
                ForEach(model.rows) { row in
                    Group {
                        if let fkID = detailAccountID(for: row) {
                            NavigationLink(value: AccountDetailView.Destination(financeKitAccountID: fkID)) {
                                rowView(for: row)
                            }
                        } else {
                            rowView(for: row)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if let fkID = unlinkableID(for: row) {
                            Button("Stop Syncing", role: .destructive) {
                                pendingUnlinkID = fkID
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Accounts")
        .navigationDestination(for: AccountDetailView.Destination.self) { destination in
            AccountDetailView(model: makeAccountDetailModel(destination.financeKitAccountID))
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if syncStatus.isSyncing {
                    ProgressView()
                } else {
                    Button("Sync Now") {
                        Task {
                            await syncStatus.syncNow()
                            await model.load()
                        }
                    }
                    .disabled(model.isLoading)
                }
            }
        }
        .refreshable {
            await syncStatus.syncNow()
            await model.load()
        }
        .task {
            await syncStatus.load()
            await model.loadIfNeeded()
        }
        .onChange(of: syncStatus.lastSyncAt) { _, _ in
            Task { await model.load() }
        }
        .sheet(item: $addingWalletAccount) { walletAccount in
            AddAccountSheet(walletAccount: walletAccount)
        }
        .alert(
            "Take Over Syncing?",
            isPresented: Binding(
                get: { pendingTakeOver != nil },
                set: { if !$0 { pendingTakeOver = nil } }
            )
        ) {
            if let pair = pendingTakeOver {
                Button("Take Over", role: .destructive) {
                    Task {
                        await model.takeOver(walletAccount: pair.wallet, budgetAccount: pair.budget)
                        pendingTakeOver = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) { pendingTakeOver = nil }
        } message: {
            if let pair = pendingTakeOver {
                let owner = pair.budget.ownerKeyName.isEmpty ? "the other device" : pair.budget.ownerKeyName
                Text("\(owner) will stop syncing \(pair.budget.name), and this iPhone will take over.")
            }
        }
        .alert(
            "Stop Syncing Account?",
            isPresented: Binding(
                get: { pendingUnlinkID != nil },
                set: { if !$0 { pendingUnlinkID = nil } }
            )
        ) {
            if let fkID = pendingUnlinkID {
                Button("Stop Syncing", role: .destructive) {
                    Task {
                        await model.unlink(financeKitAccountID: fkID)
                        pendingUnlinkID = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) { pendingUnlinkID = nil }
        } message: {
            Text("The account and its transactions stay in your budget and can be deleted from the web app.")
        }
        .alert(
            "Account Action Failed",
            isPresented: Binding(
                get: { model.actionError != nil },
                set: { if !$0 { model.dismissActionError() } }
            )
        ) {
            Button("OK", role: .cancel) { model.dismissActionError() }
        } message: {
            Text(model.actionError ?? "")
        }
    }

    private func rowView(for row: AccountJoin.Row) -> some View {
        AccountRowView(
            row: row,
            syncStatus: rowSyncStatus(for: row),
            onAdd: { addingWalletAccount = $0 },
            onTakeOver: { wallet, budget in pendingTakeOver = (wallet, budget) }
        )
    }

    private func detailAccountID(for row: AccountJoin.Row) -> UUID? {
        switch row.state {
        case .syncing(let wallet, _):
            wallet.id
        case .removedFromWallet(let budget):
            budget.syncStates.first?.financeKitAccountID ?? budget.financeKitAccountIDs.first
        case .notAdded, .syncedByOther:
            nil
        }
    }

    private func rowSyncStatus(for row: AccountJoin.Row) -> SyncStatusModel.AccountSyncStatus? {
        guard case .syncing(let wallet, let budget) = row.state else { return nil }
        if model.pausedAccountIDs.contains(wallet.id) {
            return SyncStatusModel.AccountSyncStatus(text: "Paused (Invalid Data)", tone: .error)
        }
        return syncStatus.accountStatus(financeKitAccountID: wallet.id, lastSyncedAt: budget.lastSyncedAt)
    }

    private func unlinkableID(for row: AccountJoin.Row) -> UUID? {
        switch row.state {
        case .syncing(let wallet, _):
            wallet.id
        case .removedFromWallet(let budget):
            budget.syncStates.first?.financeKitAccountID ?? budget.financeKitAccountIDs.first
        case .notAdded, .syncedByOther:
            nil
        }
    }

    private static func failureTitle(for failure: AccountsModel.Failure) -> String {
        switch failure {
        case .notConfigured: "Server Not Configured"
        case .notAuthorized: "Wallet Access Off"
        case .unauthenticated: "API Key Rejected"
        case .dataUnavailable: "Wallet Data Locked"
        case .unreachable: "Server Unreachable"
        case .other: "Couldn't Load Accounts"
        }
    }

    private static func failureMessage(for failure: AccountsModel.Failure) -> String {
        switch failure {
        case .notConfigured: "Configure your budget-server URL and API key in Settings."
        case .notAuthorized: "Grant Wallet access in Settings to see your accounts."
        case .unauthenticated: "Check your API key in Settings and pull to refresh."
        case .dataUnavailable: "Unlock your iPhone and pull to refresh."
        case .unreachable(let reason): reason.isEmpty ? "Pull to refresh when back online." : reason
        case .other(let message): message.isEmpty ? "Pull to refresh to try again." : message
        }
    }
}

#Preview {
    let source = FakeFinanceDataSource.sample()
    let api = FakeBudgetAPI()
    let settings = InMemorySettingsStore()
    let runner = FakeSyncRunner()
    NavigationStack {
        AccountsView { fkID in
            AccountDetailModel(
                financeKitAccountID: fkID,
                syncRunner: runner,
                api: api,
                settingsStore: settings,
                source: source
            )
        }
    }
    .environment(
        AccountsModel(
            source: source,
            api: api,
            settingsStore: settings,
            scheduleStore: InMemoryScheduleStore(),
            syncRunner: runner
        )
    )
    .environment(
        SyncStatusModel(
            runner: runner,
            callLog: InMemoryCallLogStore()
        )
    )
}
