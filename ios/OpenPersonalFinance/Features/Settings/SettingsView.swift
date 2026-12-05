import Domain
import Fakes
import Features
import SwiftUI

struct SettingsView: View {
    private let version = AppVersion.current

    var body: some View {
        NavigationStack {
            List {
                ServerConnectionSection()
                SyncFrequencySection()
                Section {
                    LabeledContent("Version", value: version.displayString)
                }
            }
            .navigationTitle("Settings")
        }
    }
}

#Preview {
    SettingsView()
        .environment(SettingsModel(settingsStore: InMemorySettingsStore(), api: FakeBudgetAPI()))
        .environment(
            SyncFrequencyModel(
                store: InMemoryScheduleStore(frequency: .daily),
                delivery: FakeBackgroundDelivery()
            )
        )
}
