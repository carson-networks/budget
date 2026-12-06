import Domain
import Foundation
import Observation
import os

@Observable
public final class DiagnosticsModel {
    public enum Failure: Equatable, Sendable {
        case notAuthorized
        case dataUnavailable
        case other
    }

    public private(set) var authorization: WalletAuthorization?
    public private(set) var callLogEntries: [APICallEntry] = []
    public private(set) var failure: Failure?
    private var hasLoaded = false
    private let source: any FinanceDataSource
    private let callLog: any CallLogStoring

    public init(
        source: any FinanceDataSource,
        callLog: any CallLogStoring
    ) {
        self.source = source
        self.callLog = callLog
    }

    // Keeps existing snapshot when the screen reappears; pull to refresh reloads.
    public func loadIfNeeded() async {
        guard !hasLoaded else { return }
        await load()
    }

    public func load() async {
        await loadCallLog()
        do {
            let status = try await source.authorizationStatus()
            authorization = status
            guard status == .authorized else {
                failure = .notAuthorized
                return
            }
            hasLoaded = true
            failure = nil
        } catch {
            Log.logger.error("Diagnostics read failed: \(String(describing: error), privacy: .public)")
            failure = Self.failure(for: error)
        }
    }

    public func loadCallLog() async {
        do {
            callLogEntries = try await callLog.entries().reversed()
        } catch {
            Log.logger.warning("Loading server call log failed: \(String(describing: error), privacy: .public)")
        }
    }

    private static func failure(for error: any Error) -> Failure {
        switch error as? FinanceDataError {
        case .notAuthorized: .notAuthorized
        case .dataUnavailable: .dataUnavailable
        case .invalidToken, nil: .other
        }
    }
}
