import Features
import SwiftUI
import UIKit

struct SyncBannerView: View {
    let banner: SyncStatusModel.Banner
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
            }
            if banner == .notAuthorized, let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") {
                    openURL(settingsURL)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch banner {
        case .unauthenticated: "API Key Rejected"
        case .unreachableOver24Hours: "Server Unreachable"
        case .notAuthorized: "Wallet Access Off"
        }
    }

    private var message: String {
        switch banner {
        case .unauthenticated:
            "Check your API key in Settings to resume syncing."
        case .unreachableOver24Hours:
            "Couldn't reach budget-server for over 24 hours. Check your connection or endpoint in Settings."
        case .notAuthorized:
            "Grant Wallet access in iOS Settings to resume syncing."
        }
    }

    private var systemImage: String {
        switch banner {
        case .unauthenticated: "key.slash"
        case .unreachableOver24Hours: "wifi.exclamationmark"
        case .notAuthorized: "lock.shield"
        }
    }

    private var tint: Color {
        switch banner {
        case .unauthenticated, .notAuthorized: .red
        case .unreachableOver24Hours: .orange
        }
    }
}

#Preview {
    List {
        Section {
            SyncBannerView(banner: .unauthenticated)
            SyncBannerView(banner: .unreachableOver24Hours)
            SyncBannerView(banner: .notAuthorized)
        }
    }
}
