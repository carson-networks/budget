import Domain
import Fakes
import Features
import SwiftUI

struct AccountDiagnosticsSection: View {
    let model: AccountDetailModel

    var body: some View {
        Section("Diagnostics") {
            LabeledContent("ID") {
                Text(model.financeKitAccountID.uuidString)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
            if let kind = model.accountKind {
                LabeledContent("Kind", value: kind.rawValue)
            }
            if let entry = model.walletBalance?.available {
                WalletBalanceRow(title: "Wallet Available", entry: entry, currencyCode: model.currencyCode)
            }
            if let entry = model.walletBalance?.booked {
                WalletBalanceRow(title: "Wallet Booked", entry: entry, currencyCode: model.currencyCode)
            }
            if let syncState = model.syncState {
                LabeledContent("Sync Version", value: syncState.syncVersion.formatted())
                LabeledContent("Transaction Token", value: syncState.transactionToken == nil ? "None" : "Set")
                LabeledContent("Needs Reconcile", value: syncState.needsReconcile ? "Yes" : "No")
            }
            ForEach(model.statusCounts) { count in
                LabeledContent(count.status.rawValue.capitalized, value: count.count.formatted())
            }
            if let range = model.transactionDateRange {
                LabeledContent(
                    "Dates",
                    value: (range.lowerBound..<range.upperBound).formatted(.interval.day().month().year())
                )
            }
            NavigationLink(
                "Transactions (\(model.transactions.count))",
                value: DiagnosticsTransactionsView.Destination(accountID: model.financeKitAccountID)
            )
        }
    }
}

private struct WalletBalanceRow: View {
    let title: String
    let entry: WalletBalance.Entry
    let currencyCode: String

    var body: some View {
        LabeledContent(title) {
            Text("\(entry.amount.formatted(.currency(code: currencyCode))) \(entry.creditDebitIndicator.rawValue)")
        }
        .privacySensitive()
    }
}
