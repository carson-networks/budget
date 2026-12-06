import Domain
import Fakes
import Features
import Foundation
import Live
import SwiftUI

@main
struct OpenPersonalFinanceApp: App {
    @State private var settings: SettingsModel
    @State private var onboarding: OnboardingModel
    @State private var accounts: AccountsModel
    @State private var syncStatus: SyncStatusModel
    @State private var diagnostics: DiagnosticsModel
    @State private var syncFrequency: SyncFrequencyModel
    @Environment(\.scenePhase) private var scenePhase
    private let dependencies: Dependencies

    init() {
        let dependencies = Self.dependencies()
        self.dependencies = dependencies
        _settings = State(
            initialValue: SettingsModel(
                settingsStore: dependencies.settingsStore,
                api: dependencies.budgetAPI
            )
        )
        _onboarding = State(initialValue: OnboardingModel(source: dependencies.financeData))
        _accounts = State(
            initialValue: AccountsModel(
                source: dependencies.financeData,
                api: dependencies.budgetAPI,
                settingsStore: dependencies.settingsStore
            )
        )
        _syncStatus = State(
            initialValue: SyncStatusModel(
                runner: dependencies.syncEngine,
                callLog: dependencies.callLog
            )
        )
        _diagnostics = State(
            initialValue: DiagnosticsModel(
                source: dependencies.financeData,
                callLog: dependencies.callLog
            )
        )
        _syncFrequency = State(
            initialValue: SyncFrequencyModel(
                store: dependencies.scheduleStore,
                delivery: dependencies.backgroundDelivery
            )
        )
    }

    var body: some Scene {
        WindowGroup {
            ContentView { fkID in
                AccountDetailModel(
                    financeKitAccountID: fkID,
                    syncRunner: dependencies.syncEngine,
                    api: dependencies.budgetAPI,
                    settingsStore: dependencies.settingsStore,
                    source: dependencies.financeData
                )
            }
            .environment(settings)
            .environment(onboarding)
            .environment(accounts)
            .environment(syncStatus)
            .environment(diagnostics)
            .environment(syncFrequency)
            .task { await syncFrequency.applySavedFrequency() }
            .task { await BackgroundRefresh.schedule(store: dependencies.scheduleStore) }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                Task { await BackgroundRefresh.schedule(store: dependencies.scheduleStore) }
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.handle(
                store: dependencies.scheduleStore,
                runSync: { await dependencies.runBackgroundRefresh() }
            )
        }
    }

    // Release builds on a device always read FinanceKit.
    private static func dependencies() -> Dependencies {
        #if targetEnvironment(simulator)
            return fakeDependencies()
        #elseif DEBUG
            guard ProcessInfo.processInfo.arguments.contains("-useFakeFinanceData") else { return .live() }
            return fakeDependencies()
        #else
            return .live()
        #endif
    }

    private static func fakeDependencies() -> Dependencies {
        .live(
            financeData: FakeFinanceDataSource.sample(authorizationStatus: .notDetermined),
            backgroundDelivery: FakeBackgroundDelivery()
        )
    }
}
