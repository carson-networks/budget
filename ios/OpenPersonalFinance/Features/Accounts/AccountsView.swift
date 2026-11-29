import Domain
import Fakes
import Features
import SwiftUI

struct AccountsView: View {
    @Environment(AccountsModel.self) private var model
    @State private var addingRow: AccountRow?
    @State private var takeOverTarget: TakeOverTarget?
    @State private var unlinkingRow: AccountRow?

    var body: some View {
        NavigationStack {
            Group {
                if model.isLoading && model.rows.isEmpty {
                    ProgressView()
                } else if let error = model.loadError, model.rows.isEmpty {
                    ContentUnavailableView {
                        Label("Couldn't Load Accounts", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Try Again") {
                            Task { await model.load() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else if model.rows.isEmpty {
                    ContentUnavailableView(
                        "No Accounts",
                        systemImage: "creditcard",
                        description: Text("Share an account in Wallet to add it to your budget.")
                    )
                } else {
                    accountsList
                }
            }
            .navigationTitle("Accounts")
            .task { await model.load() }
            .refreshable { await model.load() }
            .sheet(item: $addingRow) { row in
                if let wallet = row.walletAccount {
                    AddAccountSheet(
                        walletAccount: wallet,
                        existingAccounts: row.linkableExistingAccounts
                    )
                }
            }
            .confirmationDialog(
                "Take Over Account",
                isPresented: Binding(
                    get: { takeOverTarget != nil },
                    set: { if !$0 { takeOverTarget = nil } }
                ),
                presenting: takeOverTarget
            ) { target in
                ForEach(target.candidates) { candidate in
                    let label =
                        target.candidates.count == 1
                        ? "Take Over"
                        : "Take Over with \(candidate.displayName)"
                    Button(label) {
                        Task {
                            await model.takeOver(
                                walletAccountID: candidate.id,
                                existingAccountID: target.serverAccountID
                            )
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { target in
                Text(target.confirmationMessage)
            }
            .alert(
                "Stop Syncing",
                isPresented: Binding(
                    get: { unlinkingRow != nil },
                    set: { if !$0 { unlinkingRow = nil } }
                ),
                presenting: unlinkingRow
            ) { row in
                Button("Stop Syncing", role: .destructive) {
                    guard let financeKitID = row.unlinkableFinanceKitAccountID else { return }
                    Task { await model.stopSyncing(financeKitAccountID: financeKitID) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { row in
                Text(
                    "Stop syncing \(row.displayName)? The account and its transactions stay in budget and can be deleted from the web app."
                )
            }
            .alert(
                "Account Action Failed",
                isPresented: Binding(
                    get: { model.actionError != nil },
                    set: { if !$0 { model.clearActionError() } }
                )
            ) {
                Button("OK") { model.clearActionError() }
            } message: {
                if let error = model.actionError {
                    Text(error)
                }
            }
        }
    }

    private var accountsList: some View {
        List {
            if let error = model.loadError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            ForEach(model.rows) { row in
                let candidates = model.takeOverCandidates(for: row)
                AccountRowView(
                    row: row,
                    canTakeOver: !candidates.isEmpty,
                    isDisabled: model.isSubmitting,
                    onAdd: { addingRow = row },
                    onTakeOver: {
                        guard let server = row.serverAccount, !candidates.isEmpty else { return }
                        takeOverTarget = TakeOverTarget(
                            serverAccountID: server.id,
                            ownerKeyName: server.ownerKeyName,
                            candidates: candidates
                        )
                    },
                    onStopSyncing: { unlinkingRow = row }
                )
            }
        }
    }
}

private struct TakeOverTarget {
    let serverAccountID: String
    let ownerKeyName: String
    let candidates: [WalletAccount]

    var confirmationMessage: String {
        if ownerKeyName.isEmpty {
            return "Taking over this account moves syncing to this iPhone. The other device will stop syncing it."
        }
        return "Taking over this account moves syncing to this iPhone. \(ownerKeyName) will stop syncing it."
    }
}

#Preview {
    let source = FakeFinanceDataSource.sample()
    AccountsView()
        .environment(AccountsModel(source: source, linking: FakeAccountLinker.sample()))
}
