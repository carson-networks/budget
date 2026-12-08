import Domain
import Fakes
import Features
import Foundation
import Live
import SwiftUI
import UIKit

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
        let syncStatusModel = SyncStatusModel(
            runner: dependencies.syncEngine,
            callLog: dependencies.callLog
        )
        _syncStatus = State(initialValue: syncStatusModel)
        _accounts = State(
            initialValue: AccountsModel(
                source: dependencies.financeData,
                api: dependencies.budgetAPI,
                settingsStore: dependencies.settingsStore,
                scheduleStore: dependencies.scheduleStore,
                syncStatus: syncStatusModel,
                pauseStateStore: dependencies.pauseStateStore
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
                delivery: dependencies.backgroundDelivery,
                backgroundRefreshStatus: {
                    Self.backgroundRefreshStatus()
                },
                onFrequencyApplied: { frequency in
                    await BackgroundRefresh.schedule(frequency: frequency)
                }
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

    private static func backgroundRefreshStatus() -> BackgroundRefreshStatus {
        switch UIApplication.shared.backgroundRefreshStatus {
        case .available: .available
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .denied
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
