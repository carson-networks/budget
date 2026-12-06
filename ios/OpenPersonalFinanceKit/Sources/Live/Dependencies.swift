import BudgetClient
import Domain
import FinanceKitSource
import Storage
import Sync

public struct Dependencies: Sendable {
    public let financeData: any FinanceDataSource
    public let backgroundDelivery: any BackgroundDeliveryControl
    public let budgetAPI: any BudgetAPI
    public let settingsStore: any SettingsStoring
    public let scheduleStore: any ScheduleStoring
    public let pauseStateStore: any PauseStateStoring
    public let callLog: any CallLogStoring
    public let syncEngine: any SyncRunning
    private let backgroundRefreshRunner: BackgroundRefreshRunner

    public func runBackgroundRefresh() async {
        await backgroundRefreshRunner.run()
    }

    public static func live(
        financeData: (any FinanceDataSource)? = nil,
        backgroundDelivery: (any BackgroundDeliveryControl)? = nil
    ) -> Dependencies {
        let directory = AppGroupDirectory.live()
        let callLog = CallLog(directory: directory)
        let budgetAPI = LoggingBudgetAPI(inner: ConnectBudgetAPI(), callLog: callLog)
        let resolvedFinanceData = financeData ?? FinanceKitDataSource()
        let settingsStore = SettingsStore()
        let pauseStateStore = PauseStateStore(directory: directory)
        let syncEngine = SyncEngine(
            settingsStore: settingsStore,
            financeData: resolvedFinanceData,
            budgetAPI: budgetAPI,
            pauseStateStore: pauseStateStore
        )
        return Dependencies(
            financeData: resolvedFinanceData,
            backgroundDelivery: backgroundDelivery ?? FinanceKitBackgroundDelivery(),
            budgetAPI: budgetAPI,
            settingsStore: settingsStore,
            scheduleStore: ScheduleStore(directory: directory),
            pauseStateStore: pauseStateStore,
            callLog: callLog,
            syncEngine: syncEngine,
            backgroundRefreshRunner: BackgroundRefreshRunner(syncRunner: syncEngine)
        )
    }
}
