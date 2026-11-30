import Domain
import Fakes
import Features
import SwiftUI

struct AddAccountSheet: View {
    @Environment(AccountsModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let walletAccount: WalletAccount
    let existingAccounts: [BudgetAccount]

    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("New Budget Account") {
                    TextField("Account Name", text: $name, prompt: Text(walletAccount.displayName))
                    Button {
                        Task {
                            let succeeded = await model.addNewAccount(
                                walletAccount: walletAccount,
                                name: name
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
