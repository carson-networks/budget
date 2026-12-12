import Domain
import Fakes
import Features
import SwiftUI

struct ContentView: View {
    @Environment(SettingsModel.self) private var settings
    @Environment(OnboardingModel.self) private var onboarding
    @Environment(SyncStatusModel.self) private var syncStatus
    @Environment(\.scenePhase) private var scenePhase
    let makeAccountDetailModel: (UUID) -> AccountDetailModel

    var body: some View {
        Group {
            if !settings.isLoaded {
                ProgressView()
            } else if !settings.isConfigured {
                ServerSetupView()
            } else if onboarding.state == .authorized {
                TabView {
                    Tab("Accounts", systemImage: "creditcard") {
                        NavigationStack {
                            AccountsView(makeAccountDetailModel: makeAccountDetailModel)
                        }
                    }
                    Tab("Diagnostics", systemImage: "stethoscope") {
                        NavigationStack {
                            DiagnosticsView()
                        }
                    }
                    Tab("Settings", systemImage: "gear") {
                        SettingsView()
                    }
                }
                .onChange(of: scenePhase, initial: true) { _, newPhase in
                    if newPhase == .active {
                        Task { await syncStatus.syncOnForeground() }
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
    let api = FakeBudgetAPI()
    let settingsStore = InMemorySettingsStore()
    let callLog = InMemoryCallLogStore()
    let runner = FakeSyncRunner()
    let syncStatus = SyncStatusModel(runner: runner, callLog: callLog)
    ContentView { fkID in
        AccountDetailModel(
            financeKitAccountID: fkID,
            syncRunner: runner,
            api: api,
            settingsStore: settingsStore,
            source: source
        )
    }
    .environment(SettingsModel(settingsStore: settingsStore, api: api))
    .environment(OnboardingModel(source: source))
    .environment(
        AccountsModel(
            source: source,
            api: api,
            settingsStore: settingsStore,
            scheduleStore: InMemoryScheduleStore(),
            syncStatus: syncStatus
        )
    )
    .environment(syncStatus)
    .environment(
        DiagnosticsModel(source: source, callLog: callLog)
    )
    .environment(SyncFrequencyModel(store: InMemoryScheduleStore(), delivery: FakeBackgroundDelivery()))
}
