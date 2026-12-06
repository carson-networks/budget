import Domain

// Runs BGAppRefreshTask syncs under the 20s run budget and cancels cleanly on expiration.
package final class BackgroundRefreshRunner: Sendable {
    private let coordinator: WakeCoordinator
    private let runBudget: Duration
    private let syncRunner: any SyncRunning

    package init(
        syncRunner: any SyncRunning,
        runBudget: Duration = .seconds(20),
        gracePeriod: Duration = .seconds(3)
    ) {
        self.coordinator = WakeCoordinator(gracePeriod: gracePeriod)
        self.runBudget = runBudget
        self.syncRunner = syncRunner
    }

    package func run() async {
        await coordinator.run(timeout: runBudget) { [syncRunner] in
            _ = await syncRunner.run(trigger: .backgroundRefresh)
        }
    }
}
