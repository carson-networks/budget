import Domain
import Foundation

public actor FakeSyncRunner: SyncRunning {
    private var defaultResult: SyncRunResult
    private var resultQueue: [SyncRunResult]
    private var delay: Duration?

    public private(set) var triggers: [SyncTrigger] = []
    public private(set) var syncedAccountIDs: [UUID] = []
    public private(set) var resyncAccountIDs: [UUID] = []

    public init(
        result: SyncRunResult = SyncRunResult(status: .completed),
        results: [SyncRunResult] = [],
        delay: Duration? = nil
    ) {
        self.defaultResult = result
        self.resultQueue = results
        self.delay = delay
    }

    public func setResult(_ result: SyncRunResult) {
        defaultResult = result
    }

    public func enqueueResults(_ results: [SyncRunResult]) {
        resultQueue.append(contentsOf: results)
    }

    @discardableResult
    public func run(trigger: SyncTrigger) async -> SyncRunResult {
        triggers.append(trigger)
        return await nextResult()
    }

    @discardableResult
    public func syncAccount(financeKitAccountID: UUID) async -> SyncRunResult {
        syncedAccountIDs.append(financeKitAccountID)
        return await nextResult()
    }

    @discardableResult
    public func resync(financeKitAccountID: UUID) async -> SyncRunResult {
        resyncAccountIDs.append(financeKitAccountID)
        return await nextResult()
    }

    private func nextResult() async -> SyncRunResult {
        if let delay {
            try? await Task.sleep(for: delay)
        }
        if !resultQueue.isEmpty {
            return resultQueue.removeFirst()
        }
        return defaultResult
    }
}
