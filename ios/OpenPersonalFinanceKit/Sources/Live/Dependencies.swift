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
        let syncEngine = SyncEngine(
            settingsStore: settingsStore,
            financeData: resolvedFinanceData,
            budgetAPI: budgetAPI
        )
        return Dependencies(
            financeData: resolvedFinanceData,
            backgroundDelivery: backgroundDelivery ?? FinanceKitBackgroundDelivery(),
            budgetAPI: budgetAPI,
            settingsStore: settingsStore,
            scheduleStore: ScheduleStore(directory: directory),
            callLog: callLog,
            syncEngine: syncEngine,
            backgroundRefreshRunner: BackgroundRefreshRunner(syncRunner: syncEngine)
        )
    }
}
