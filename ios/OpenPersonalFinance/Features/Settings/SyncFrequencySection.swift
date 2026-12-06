import Domain
import Fakes
import Features
import SwiftUI

struct SyncFrequencySection: View {
    @Environment(SyncFrequencyModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Section {
            Picker(
                "Frequency",
                selection: Binding(get: { model.frequency }, set: { value in Task { await model.select(value) } })
            ) {
                ForEach(SyncFrequency.allCases, id: \.self) { frequency in
                    Text(Self.title(for: frequency))
                }
            }
            .disabled(model.isSaving)
            if model.showsBackgroundRefreshWarning {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Background App Refresh Off")
                            .font(.subheadline.weight(.medium))
                        Text(Self.backgroundRefreshMessage(for: model.backgroundRefreshStatus))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            if model.failed {
                Text("Couldn't change sync schedule. Try again.")
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Sync Schedule")
        } footer: {
            Text("iOS decides the exact timing, and Background App Refresh must be on for OpenPersonalFinance.")
        }
        .task { model.refreshBackgroundRefreshStatus() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                model.refreshBackgroundRefreshStatus()
            }
        }
    }

    private static func title(for frequency: SyncFrequency) -> String {
        switch frequency {
        case .hourly: "Hourly"
        case .daily: "Daily"
        case .weekly: "Weekly"
        case .off: "Manual Only"
        }
    }

    private static func backgroundRefreshMessage(for status: BackgroundRefreshStatus) -> String {
        switch status {
        case .available: ""
        case .denied: "Turn on Background App Refresh for OpenPersonalFinance in iOS Settings."
        case .restricted: "Background App Refresh is restricted on this iPhone."
        }
    }
}

#Preview("Available") {
    List {
        SyncFrequencySection()
    }
    .environment(
        SyncFrequencyModel(
            store: InMemoryScheduleStore(frequency: .hourly),
            delivery: FakeBackgroundDelivery()
        )
    )
}

#Preview("Background Refresh Off") {
    List {
        SyncFrequencySection()
    }
    .environment(
        SyncFrequencyModel(
            store: InMemoryScheduleStore(frequency: .hourly),
            delivery: FakeBackgroundDelivery(),
            backgroundRefreshStatus: { .denied }
        )
    )
}
