import Domain
import Foundation
import Testing

@testable import Storage

@Suite struct PauseStateStoreTests {
    @Test func pausesOnThirdConsecutiveInvalidArgumentAndClears() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PauseStateStore(directory: AppGroupDirectory(url: dir))
        let accountID = UUID()
        let now = Date(timeIntervalSince1970: 1_770_000_000)

        let first = try await store.recordInvalidArgument(for: accountID, appVersion: "1.0 (1)", now: now)
        #expect(first.consecutiveInvalidArgumentCount == 1)
        #expect(!first.isPaused)

        let second = try await store.recordInvalidArgument(for: accountID, appVersion: "1.0 (1)", now: now)
        #expect(second.consecutiveInvalidArgumentCount == 2)
        #expect(!second.isPaused)

        let third = try await store.recordInvalidArgument(for: accountID, appVersion: "1.0 (1)", now: now)
        #expect(third.consecutiveInvalidArgumentCount == 3)
        #expect(third.isPaused)
        #expect(try await store.pausedAccountIDs(appVersion: "1.0 (1)") == [accountID])

        // App update clears pause state.
        #expect(try await store.pausedAccountIDs(appVersion: "1.1 (2)").isEmpty)

        // Manual clear removes pause state for the same version.
        _ = try await store.recordInvalidArgument(for: accountID, appVersion: "1.1 (2)", now: now)
        _ = try await store.recordInvalidArgument(for: accountID, appVersion: "1.1 (2)", now: now)
        _ = try await store.recordInvalidArgument(for: accountID, appVersion: "1.1 (2)", now: now)
        #expect(try await store.pausedAccountIDs(appVersion: "1.1 (2)") == [accountID])
        try await store.clear(for: accountID, appVersion: "1.1 (2)")
        #expect(try await store.pausedAccountIDs(appVersion: "1.1 (2)").isEmpty)
    }

    @Test func recoversFromCorruptFile() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let directory = AppGroupDirectory(url: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: directory.pauseStateFile)

        let store = PauseStateStore(directory: directory)
        #expect(try await store.pausedAccountIDs(appVersion: "1.0 (1)").isEmpty)
    }
}
