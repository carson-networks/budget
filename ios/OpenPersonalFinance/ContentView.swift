import Domain
import Fakes
import Features
import SwiftUI

struct ContentView: View {
    @Environment(SettingsModel.self) private var settings
    @Environment(OnboardingModel.self) private var onboarding

    var body: some View {
        Group {
            if !settings.isLoaded {
                ProgressView()
            } else if !settings.isConfigured {
                ServerSetupView()
            } else if onboarding.state == .authorized {
                TabView {
                    Tab("Accounts", systemImage: "creditcard") {
                        AccountsView()
                    }
                    Tab("Settings", systemImage: "gear") {
                        SettingsView()
                    }
                }
            } else {
                OnboardingView()
            }
        }
        .task { await settings.load() }
    }
}

#Preview {
    let source = FakeFinanceDataSource.sample(authorizationStatus: .notDetermined)
    ContentView()
        .environment(SettingsModel(connection: FakeServerConnection()))
        .environment(OnboardingModel(source: source))
        .environment(AccountsModel(source: source, linking: FakeAccountLinker.sample()))
        .environment(
            DiagnosticsModel(
                source: source, history: FakeWalletHistoryReader.sample())
        )
        .environment(SyncFrequencyModel(schedule: FakeSyncSchedule()))
        .environment(WakeLogModel(activity: FakeActivityReader.sample()))
}
