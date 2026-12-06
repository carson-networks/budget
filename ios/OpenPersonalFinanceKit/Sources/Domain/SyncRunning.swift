import Foundation

public protocol SyncRunning: Sendable {
    @discardableResult
    func run(trigger: SyncTrigger) async -> SyncRunResult

    @discardableResult
    func syncAccount(financeKitAccountID: UUID) async -> SyncRunResult

    @discardableResult
    func resync(financeKitAccountID: UUID) async -> SyncRunResult
}
