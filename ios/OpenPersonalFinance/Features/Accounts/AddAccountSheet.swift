import Domain
import Fakes
import Features
import SwiftUI

struct AddAccountSheet: View {
    @Environment(AccountsModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let walletAccount: WalletAccount
    @State private var name = ""

    private var candidates: [BudgetAccount] {
        model.linkCandidates(for: walletAccount)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Account Name", text: $name, prompt: Text(walletAccount.displayName))
                    LabeledContent("Type", value: typeLabel)
                    LabeledContent("Subtype", value: walletAccount.budgetAccountSubType.rawValue)
                } header: {
                    Text("New Budget Account")
                } footer: {
                    Text("Leave the name blank to use \(walletAccount.displayName).")
                }

                Section {
                    Button {
                        Task {
                            if await model.addNewAccount(walletAccount: walletAccount, customName: name) {
                                dismiss()
                            }
                        }
                    } label: {
                        HStack {
                            Text("Add to Budget")
                            Spacer()
                            if model.isLinkingNewAccount {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(model.isMutating)
                }

                if !candidates.isEmpty {
                    Section {
                        ForEach(candidates) { candidate in
                            Button {
                                Task {
                                    if await model.linkToExistingAccount(
                                        walletAccount: walletAccount,
                                        existingAccountID: candidate.id
                                    ) {
                                        dismiss()
                                    }
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(candidate.name)
                                        Text(Self.candidateSubtitle(for: candidate))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if model.isLinkingExistingAccount(candidate.id) {
                                        ProgressView()
                                    }
                                }
                            }
                            .disabled(model.isMutating)
                        }
                    } header: {
                        Text("Link to Existing")
                    } footer: {
                        Text("Linking to an existing account takes over syncing from the other device.")
                    }
                }
            }
            .navigationTitle("Add Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private var typeLabel: String {
        switch walletAccount.budgetAccountType {
        case .cash: "Cash"
        case .creditCards: "Credit Cards"
        }
    }

    private static func candidateSubtitle(for candidate: BudgetAccount) -> String {
        if candidate.ownedByCaller {
            return candidate.ownerKeyName.isEmpty
                ? "Linked on previous device"
                : "Linked on previous device (\(candidate.ownerKeyName))"
        }
        return candidate.ownerKeyName.isEmpty
            ? "Unowned"
            : "Currently synced by \(candidate.ownerKeyName)"
    }
}

#Preview {
    let source = FakeFinanceDataSource.sample()
    let model = AccountsModel(
        source: source,
        api: FakeBudgetAPI(),
        settingsStore: InMemorySettingsStore(),
        scheduleStore: InMemoryScheduleStore()
    )
    AddAccountSheet(
        walletAccount: WalletAccount(
            id: UUID(),
            displayName: "Apple Card",
            institutionName: "Apple",
            kind: .liability,
            currencyCode: "USD"
        )
    )
    .environment(model)
}
