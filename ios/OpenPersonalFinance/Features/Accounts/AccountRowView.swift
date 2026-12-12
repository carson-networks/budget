import Domain
import Fakes
import Features
import SwiftUI

struct AccountRowView: View {
    let row: AccountJoin.Row
    let syncStatus: SyncStatusModel.AccountSyncStatus?
    let onAdd: (WalletAccount) -> Void
    let onTakeOver: (WalletAccount, BudgetAccount) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(statusColor)
            }
            Spacer()
            actionButton
        }
        .padding(.vertical, 4)
        .privacySensitive()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        if let subtitle {
            return "\(title), \(subtitle), \(statusText)"
        }
        return "\(title), \(statusText)"
    }

    private var title: String {
        switch row.state {
        case .notAdded(let wallet):
            wallet.displayName
        case .syncing(let wallet, _):
            wallet.displayName
        case .syncedByOther(let wallet, _, _):
            wallet.displayName
        case .removedFromWallet(let budget):
            budget.name
        }
    }

    private var subtitle: String? {
        switch row.state {
        case .notAdded(let wallet):
            wallet.institutionName
        case .syncing(let wallet, let budget):
            budget.name == wallet.displayName ? wallet.institutionName : "Budget: \(budget.name)"
        case .syncedByOther(_, let budget, _):
            "Budget: \(budget.name)"
        case .removedFromWallet:
            "No longer shared in Wallet"
        }
    }

    private var statusText: String {
        switch row.state {
        case .notAdded:
            "Not Added"
        case .syncing:
            syncStatus?.text ?? "Syncing"
        case .syncedByOther(_, _, let ownerKeyName):
            ownerKeyName.isEmpty ? "Synced by Another Key" : "Synced by \(ownerKeyName)"
        case .removedFromWallet:
            "Removed from Wallet"
        }
    }

    private var statusColor: Color {
        switch row.state {
        case .notAdded:
            .secondary
        case .syncing:
            switch syncStatus?.tone {
            case .positive, nil: .green
            case .warning: .orange
            case .error: .red
            case .neutral: .secondary
            }
        case .syncedByOther:
            .orange
        case .removedFromWallet:
            .red
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        switch row.state {
        case .notAdded(let wallet):
            Button("Add to Budget") {
                onAdd(wallet)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        case .syncedByOther(let wallet, let budget, _):
            Button("Take Over") {
                onTakeOver(wallet, budget)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        case .syncing, .removedFromWallet:
            EmptyView()
        }
    }
}

#Preview {
    let wallet = WalletAccount(
        id: UUID(),
        displayName: "Apple Card",
        institutionName: "Apple",
        kind: .liability,
        currencyCode: "USD"
    )
    List {
        AccountRowView(
            row: AccountJoin.Row(id: "1", state: .notAdded(wallet)),
            syncStatus: nil,
            onAdd: { _ in },
            onTakeOver: { _, _ in }
        )
    }
}
