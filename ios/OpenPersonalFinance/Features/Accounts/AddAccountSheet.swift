import Domain
import Fakes
import Features
import SwiftUI

struct AddAccountSheet: View {
    @Environment(AccountsModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let walletAccount: WalletAccount
    let existingAccounts: [BudgetAccount]

    @State private var name: String
    @State private var assetSubType: BudgetAccountSubType

    init(walletAccount: WalletAccount, existingAccounts: [BudgetAccount]) {
        self.walletAccount = walletAccount
        self.existingAccounts = existingAccounts
        _name = State(initialValue: walletAccount.displayName)
        _assetSubType = State(
            initialValue: BudgetAccountSubType.defaultAssetSubType(
                forDisplayName: walletAccount.displayName
            )
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("New Budget Account") {
                    TextField("Account Name", text: $name)
                    if walletAccount.kind == .asset {
                        Picker("Account Type", selection: $assetSubType) {
                            ForEach(BudgetAccountSubType.assetOptions, id: \.self) { option in
                                Text(Self.assetOptionLabel(option)).tag(option)
                            }
                        }
                    }
                    Button {
                        Task {
                            let succeeded = await model.addNewAccount(
                                walletAccount: walletAccount,
                                name: name,
                                assetSubType: walletAccount.kind == .asset ? assetSubType : nil
                            )
                            if succeeded { dismiss() }
                        }
                    } label: {
                        HStack {
                            Text("Add to Budget")
                            Spacer()
                            if model.isSubmitting {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(model.isSubmitting)
                }

                if !existingAccounts.isEmpty {
                    Section {
                        ForEach(existingAccounts) { existing in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(existing.name)
                                    if !existing.ownerKeyName.isEmpty {
                                        Text("Synced by \(existing.ownerKeyName)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button("Link to Existing") {
                                    Task {
                                        let succeeded = await model.linkToExistingAccount(
                                            walletAccount: walletAccount,
                                            existingAccountID: existing.id
                                        )
                                        if succeeded { dismiss() }
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(model.isSubmitting)
                            }
                        }
                    } header: {
                        Text("Link to Existing")
                    } footer: {
                        Text(
                            "Linking to an existing account moves syncing to this iPhone and keeps its history in budget."
                        )
                    }
                }
            }
            .navigationTitle("Add to Budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(model.isSubmitting)
                }
            }
        }
    }

    private static func assetOptionLabel(_ option: BudgetAccountSubType) -> String {
        switch option {
        case .appleCash:
            "Cash"
        case .appleSavings:
            "Savings"
        case .appleCard:
            "Credit Card"
        }
    }
}

#Preview {
    if let account = FakeAccountLinker.sampleAccounts().first {
        AddAccountSheet(walletAccount: account, existingAccounts: [])
            .environment(
                AccountsModel(
                    source: FakeFinanceDataSource.sample(),
                    linking: FakeAccountLinker.sample()
                )
            )
    }
}
