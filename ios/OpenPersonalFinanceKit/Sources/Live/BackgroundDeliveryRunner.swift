import Domain
import Sync

// Runs FinanceKit background delivery wakes sequentially and cancels them cleanly on termination.
public final class BackgroundDeliveryRunner: Sendable {
    private let coordinator: WakeCoordinator
    private let runBudget: Duration
    private let makeSyncRunner: @Sendable () -> any SyncRunning

    public init(
        runBudget: Duration = .seconds(20),
        gracePeriod: Duration = .seconds(3),
        makeSyncRunner: @escaping @Sendable () -> any SyncRunning = { Dependencies.live().syncEngine }
    ) {
        self.coordinator = WakeCoordinator(gracePeriod: gracePeriod)
        self.runBudget = runBudget
        self.makeSyncRunner = makeSyncRunner
    }

    public func didReceiveData() async {
        await coordinator.run(timeout: runBudget) { [makeSyncRunner] in
            _ = await makeSyncRunner().run(trigger: .backgroundDelivery)
        }
    }

    public func willTerminate() async {
        await coordinator.cancelAll()
    }
}
