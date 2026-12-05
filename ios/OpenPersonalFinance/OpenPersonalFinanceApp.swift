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
    @State private var diagnostics: DiagnosticsModel
    @State private var syncFrequency: SyncFrequencyModel

    init() {
        let dependencies = Self.dependencies()
        _settings = State(
            initialValue: SettingsModel(
                settingsStore: dependencies.settingsStore,
                api: dependencies.budgetAPI
            )
        )
        _onboarding = State(initialValue: OnboardingModel(source: dependencies.financeData))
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
            ContentView()
                .environment(settings)
                .environment(onboarding)
                .environment(diagnostics)
                .environment(syncFrequency)
                .task { await syncFrequency.applySavedFrequency() }
                .task { await BackgroundRefresh.schedule() }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            // Scheduled first, so the next refresh is requested even if this one runs out of time.
            await BackgroundRefresh.schedule()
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
