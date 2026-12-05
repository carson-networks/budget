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

    public static func live(
        financeData: (any FinanceDataSource)? = nil,
        backgroundDelivery: (any BackgroundDeliveryControl)? = nil
    ) -> Dependencies {
        let directory = AppGroupDirectory.live()
        let callLog = CallLog(directory: directory)
        let budgetAPI = LoggingBudgetAPI(inner: ConnectBudgetAPI(), callLog: callLog)
        return Dependencies(
            financeData: financeData ?? FinanceKitDataSource(),
            backgroundDelivery: backgroundDelivery ?? FinanceKitBackgroundDelivery(),
            budgetAPI: budgetAPI,
            settingsStore: SettingsStore(),
            scheduleStore: ScheduleStore(directory: directory),
            callLog: callLog
        )
    }
}
