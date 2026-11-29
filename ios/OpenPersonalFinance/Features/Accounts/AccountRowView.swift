import Domain
import Fakes
import SwiftUI

struct AccountRowView: View {
    let row: AccountRow
    let canTakeOver: Bool
    let isDisabled: Bool
    let onAdd: () -> Void
    let onTakeOver: () -> Void
    let onStopSyncing: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(row.displayName)
                    .font(.headline)
                if let institution = row.institutionName, !institution.isEmpty {
                    Text(institution)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text(statusLabel)
                    .font(.caption)
                    .foregroundStyle(statusColor)
            }
            Spacer()
            AccountRowActionButton(
                row: row,
                canTakeOver: canTakeOver,
                isDisabled: isDisabled,
                onAdd: onAdd,
                onTakeOver: onTakeOver
            )
        }
        .padding(.vertical, 2)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canStopSyncing {
                Button("Stop Syncing", role: .destructive, action: onStopSyncing)
                    .disabled(isDisabled)
            }
        }
    }

    private var canStopSyncing: Bool {
        switch row.state {
        case .syncing, .removedFromWallet:
            row.unlinkableFinanceKitAccountID != nil
        case .notAdded, .syncedByOther, .deletedOnServer:
            false
        }
    }

    private var statusLabel: String {
        switch row.state {
        case .notAdded:
            "Not Added"
        case .syncing:
            "Syncing"
        case .syncedByOther(let ownerKeyName):
            ownerKeyName.isEmpty ? "Synced by Another Device" : "Synced by \(ownerKeyName)"
        case .removedFromWallet:
            "Removed from Wallet"
        case .deletedOnServer:
            "Deleted on Server"
        }
    }

    private var statusColor: Color {
        switch row.state {
        case .syncing:
            .green
        case .notAdded, .syncedByOther:
            .secondary
        case .removedFromWallet, .deletedOnServer:
            .orange
        }
    }
}

private struct AccountRowActionButton: View {
    let row: AccountRow
    let canTakeOver: Bool
    let isDisabled: Bool
    let onAdd: () -> Void
    let onTakeOver: () -> Void

    var body: some View {
        switch row.state {
        case .notAdded, .deletedOnServer:
            if row.walletAccount != nil {
                Button("Add to Budget", action: onAdd)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(isDisabled)
            }
        case .syncedByOther:
            if canTakeOver {
                Button("Take Over", action: onTakeOver)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isDisabled)
            }
        case .syncing, .removedFromWallet:
            EmptyView()
        }
    }
}

#Preview {
    let rows = AccountJoin.rows(walletAccounts: FakeAccountLinker.sampleAccounts(), serverAccounts: [])
    List(rows) { row in
        AccountRowView(
            row: row,
            canTakeOver: false,
            isDisabled: false,
            onAdd: {},
            onTakeOver: {},
            onStopSyncing: {}
        )
    }
}
