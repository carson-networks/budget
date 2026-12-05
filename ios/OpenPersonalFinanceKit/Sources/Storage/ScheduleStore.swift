import Domain
import Foundation
import os

package actor ScheduleStore: ScheduleStoring {
    private struct ScheduleFile: Codable {
        let frequency: String
        let updatedAt: Double
    }

    private let directory: AppGroupDirectory

    package init(directory: AppGroupDirectory) {
        self.directory = directory
    }

    package func frequency() throws -> SyncFrequency? {
        let file = directory.scheduleFile
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let data = try Data(contentsOf: file)
        let decoded: ScheduleFile
        do {
            decoded = try JSONDecoder().decode(ScheduleFile.self, from: data)
        } catch {
            Log.logger.warning("Ignoring corrupt schedule file: \(String(describing: error), privacy: .public)")
            return nil
        }
        guard let frequency = SyncFrequency(rawValue: decoded.frequency) else {
            Log.logger.warning("Ignoring malformed schedule frequency: \(decoded.frequency, privacy: .public)")
            return nil
        }
        return frequency
    }

    package func save(_ frequency: SyncFrequency) throws {
        try directory.ensureCreated()
        let payload = ScheduleFile(frequency: frequency.rawValue, updatedAt: Date().timeIntervalSince1970)
        let data = try JSONEncoder().encode(payload)
        try data.write(
            to: directory.scheduleFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
