public protocol SyncRunning: Sendable {
    @discardableResult
    func run(trigger: SyncTrigger) async -> SyncRunResult
}
