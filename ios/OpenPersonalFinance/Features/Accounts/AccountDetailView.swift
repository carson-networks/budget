import Domain
import Fakes
import Features
import SwiftUI

struct AccountDetailView: View {
    struct Destination: Hashable {
        let financeKitAccountID: UUID
    }

    @State var model: AccountDetailModel
    @Environment(\.dismiss) private var dismiss
    @State private var showingResyncConfirm = false
    @State private var showingUnlinkConfirm = false

    var body: some View {
        List {
            Section("Account") {
                if let institution = model.institutionName, !institution.isEmpty {
                    LabeledContent("Institution", value: institution)
                }
                LabeledContent("Balance") {
                    if let balance = model.balance {
                        Text(balance.formatted(.currency(code: model.currencyCode)))
                            .privacySensitive()
                    } else {
                        Text("—")
                            .foregroundStyle(.secondary)
                    }
                }
                if let creditLimit = model.creditLimit {
                    LabeledContent("Credit Limit") {
                        Text(creditLimit.formatted(.currency(code: model.currencyCode)))
                            .privacySensitive()
                    }
                }
                LabeledContent("Last Synced") {
                    if let lastSyncedAt = model.lastSyncedAt {
                        Text(lastSyncedAt.formatted(date: .abbreviated, time: .shortened))
                    } else {
                        Text("Never")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Actions") {
                Button {
                    Task { await model.syncNow() }
                } label: {
                    HStack {
                        Text("Sync Now")
                        if model.isSyncing {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(model.isSyncing || model.isUnlinking)

                Button("Full Resync") {
                    showingResyncConfirm = true
                }
                .disabled(model.isSyncing || model.isUnlinking)
                .confirmationDialog(
                    "Full Resync?",
                    isPresented: $showingResyncConfirm,
                    titleVisibility: .visible
                ) {
                    Button("Full Resync") {
                        Task { await model.fullResync() }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(
                        "This resets the sync cursor and replays all Wallet transactions for this account, restoring missing rows and removing stray ones."
                    )
                }

                Button("Stop Syncing", role: .destructive) {
                    showingUnlinkConfirm = true
                }
                .disabled(model.isSyncing || model.isUnlinking)
                .confirmationDialog(
                    "Stop Syncing Account?",
                    isPresented: $showingUnlinkConfirm,
                    titleVisibility: .visible
                ) {
                    Button("Stop Syncing", role: .destructive) {
                        Task { await model.stopSyncing() }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The account and its transactions stay in your budget and can be deleted from the web app.")
                }
            }
        }
        .navigationTitle(model.accountName)
        .refreshable {
            await model.load()
        }
        .task {
            await model.load()
        }
        .onChange(of: model.didUnlink) { _, unlinked in
            if unlinked {
                dismiss()
            }
        }
        .alert(
            "Account Action Failed",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.dismissError() } }
            )
        ) {
            Button("OK", role: .cancel) { model.dismissError() }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

#Preview {
    let source = FakeFinanceDataSource.sample()
    let cardID = UUID()
    let budgetAccount = BudgetAccount(
        id: UUID(),
        name: "Apple Card",
        type: .creditCards,
        subType: "apple_card",
        balance: Decimal(string: "412.50"),
        creditLimit: Decimal(string: "10000"),
        lastSyncedAt: Date(),
        financeKitAccountIDs: [cardID],
        ownerKeyName: "Carson's iPhone",
        ownedByCaller: true
    )
    let api = FakeBudgetAPI(accounts: [budgetAccount])
    let settings = InMemorySettingsStore(
        settings: ServerSettings(
            endpoint: URL(filePath: "/"),
            apiKey: "test-key"
        )
    )
    NavigationStack {
        AccountDetailView(
            model: AccountDetailModel(
                financeKitAccountID: cardID,
                syncRunner: FakeSyncRunner(),
                api: api,
                settingsStore: settings,
                source: source
            )
        )
    }
}
