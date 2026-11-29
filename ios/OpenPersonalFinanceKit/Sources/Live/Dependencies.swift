import BudgetClient
import Domain
import FinanceKitSource
import Storage
import Sync

public struct Dependencies: Sendable {
    public let financeData: any FinanceDataSource
    public let history: any WalletHistoryReading
    public let schedule: any SyncScheduling
    public let activity: any ActivityReading
    public let serverConnection: any ServerConnecting
    public let accountLinking: any AccountLinking
    public let wakes: BackgroundWakes

    public static func live(
        financeData: (any FinanceDataSource)? = nil,
        backgroundDelivery: (any BackgroundDeliveryControl)? = nil
    ) -> Dependencies {
        let financeData = financeData ?? FinanceKitDataSource()
        let database = StorageDatabase(directory: .live())
        let tokens = TokenStore(database: database)
        let wakeLog = WakeLog(database: database)
        let settingsStore = SettingsStore()
        let api = ConnectBudgetAPI()
        return Dependencies(
            financeData: financeData,
            history: WalletHistoryReader(source: financeData, tokens: tokens),
            schedule: SyncSchedule(
                store: ScheduleStore(database: database),
                delivery: backgroundDelivery ?? FinanceKitBackgroundDelivery()
            ),
            activity: ActivityReader(wakes: wakeLog),
            serverConnection: ServerConnection(store: settingsStore, api: api),
            accountLinking: AccountLinker(settings: settingsStore, api: api, tokens: tokens),
            wakes: BackgroundWakes(probe: WakeProbe(source: financeData, tokens: tokens, log: wakeLog))
        )
    }
}
