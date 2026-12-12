import Domain
import Foundation
import os

package actor PauseStateStore: PauseStateStoring {
    package static let pauseThreshold = 3

    private struct Entry: Codable {
        let consecutiveInvalidArgumentCount: Int
        let pausedAt: Double?
    }

    private struct PauseStateFile: Codable {
        let appVersion: String
        var accounts: [String: Entry]
    }

    private let directory: AppGroupDirectory

    package init(directory: AppGroupDirectory) {
        self.directory = directory
    }

    package func state(for financeKitAccountID: UUID, appVersion: String) throws -> AccountPauseState {
        let file = try loadFile(appVersion: appVersion)
        guard let entry = file.accounts[financeKitAccountID.uuidString] else {
            return AccountPauseState(financeKitAccountID: financeKitAccountID)
        }
        return AccountPauseState(
            financeKitAccountID: financeKitAccountID,
            consecutiveInvalidArgumentCount: entry.consecutiveInvalidArgumentCount,
            pausedAt: entry.pausedAt.map { Date(timeIntervalSince1970: $0) }
        )
    }

    package func pausedAccountIDs(appVersion: String) throws -> Set<UUID> {
        let file = try loadFile(appVersion: appVersion)
        var paused: Set<UUID> = []
        for (rawID, entry) in file.accounts where entry.pausedAt != nil {
            if let uuid = UUID(uuidString: rawID) {
                paused.insert(uuid)
            }
        }
        return paused
    }

    package func recordInvalidArgument(
        for financeKitAccountID: UUID,
        appVersion: String,
        now: Date
    ) throws -> AccountPauseState {
        var file = try loadFile(appVersion: appVersion)
        let key = financeKitAccountID.uuidString
        let previous = file.accounts[key]
        let nextCount = (previous?.consecutiveInvalidArgumentCount ?? 0) + 1
        let pausedAt: Double? =
            if let existingPausedAt = previous?.pausedAt {
                existingPausedAt
            } else if nextCount >= Self.pauseThreshold {
                now.timeIntervalSince1970
            } else {
                nil
            }
        file.accounts[key] = Entry(
            consecutiveInvalidArgumentCount: nextCount,
            pausedAt: pausedAt
        )
        try writeFile(file)
        return AccountPauseState(
            financeKitAccountID: financeKitAccountID,
            consecutiveInvalidArgumentCount: nextCount,
            pausedAt: pausedAt.map { Date(timeIntervalSince1970: $0) }
        )
    }

    package func clear(for financeKitAccountID: UUID, appVersion: String) throws {
        var file = try loadFile(appVersion: appVersion)
        let key = financeKitAccountID.uuidString
        guard file.accounts.removeValue(forKey: key) != nil else { return }
        try writeFile(file)
    }

    private func loadFile(appVersion: String) throws -> PauseStateFile {
        let fileURL = directory.pauseStateFile
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return PauseStateFile(appVersion: appVersion, accounts: [:])
        }
        let data = try Data(contentsOf: fileURL)
        let decoded: PauseStateFile
        do {
            decoded = try JSONDecoder().decode(PauseStateFile.self, from: data)
        } catch {
            Log.logger.warning("Ignoring corrupt pause state file: \(String(describing: error), privacy: .public)")
            return PauseStateFile(appVersion: appVersion, accounts: [:])
        }
        guard decoded.appVersion == appVersion else {
            return PauseStateFile(appVersion: appVersion, accounts: [:])
        }
        return decoded
    }

    private func writeFile(_ file: PauseStateFile) throws {
        try directory.ensureCreated()
        let data = try JSONEncoder().encode(file)
        try data.write(
            to: directory.pauseStateFile,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }
}
