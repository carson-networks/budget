import SwiftUI

struct StaleSyncBannerView: View {
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("Sync Is Behind Schedule")
                    .font(.headline)
                Text(
                    "At least one account hasn't synced within its expected schedule. Pull to refresh or tap Sync Now."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "clock.badge.exclamationmark")
                .foregroundStyle(.orange)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    List {
        Section {
            StaleSyncBannerView()
        }
    }
}
