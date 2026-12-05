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
                    Tab("Diagnostics", systemImage: "stethoscope") {
                        NavigationStack {
                            DiagnosticsView()
                        }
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
        .environment(SettingsModel(settingsStore: InMemorySettingsStore(), api: FakeBudgetAPI()))
        .environment(OnboardingModel(source: source))
        .environment(DiagnosticsModel(source: source, callLog: InMemoryCallLogStore()))
        .environment(SyncFrequencyModel(store: InMemoryScheduleStore(), delivery: FakeBackgroundDelivery()))
}
