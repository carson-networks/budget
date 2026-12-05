import Domain
import Foundation
import os

package actor CallLog: CallLogStoring {
    package static let capacity = 200

    private struct StoredEntry: Codable {
        let id: String
        let timestamp: Double
        let method: String
        let durationMs: Int
        let outcome: String
        let summary: String

        init(entry: APICallEntry) {
            self.id = entry.id.uuidString
            self.timestamp = entry.date.timeIntervalSince1970
            self.method = entry.method
            self.durationMs = entry.durationMs
            self.outcome = entry.outcome.rawValue
            self.summary = entry.summary
        }

        func toDomain() -> APICallEntry? {
            guard let uuid = UUID(uuidString: id),
                let outcome = APICallEntry.Outcome(rawValue: outcome)
            else {
                return nil
            }
            return APICallEntry(
                id: uuid,
                date: Date(timeIntervalSince1970: timestamp),
                method: method,
                durationMs: durationMs,
                outcome: outcome,
                summary: summary
            )
        }
    }

    private let directory: AppGroupDirectory

    package init(directory: AppGroupDirectory) {
        self.directory = directory
    }

    package func append(_ entry: APICallEntry) throws {
        try directory.ensureCreated()
        let file = directory.callLogFile
        try coordinateWrite(at: file) { coordinatedURL in
            var existing = readStoredEntries(at: coordinatedURL)
            existing.append(StoredEntry(entry: entry))
            if existing.count > Self.capacity {
                existing = Array(existing.suffix(Self.capacity))
            }
            let data = try JSONEncoder().encode(existing)
            try data.write(to: coordinatedURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    package func entries() throws -> [APICallEntry] {
        let file = directory.callLogFile
        return try coordinateRead(at: file) { coordinatedURL in
            readStoredEntries(at: coordinatedURL).compactMap { stored in
                guard let domain = stored.toDomain() else {
                    Log.logger.warning("Skipping malformed call log entry \(stored.id, privacy: .public)")
                    return nil
                }
                return domain
            }
        }
    }

    private func readStoredEntries(at url: URL) -> [StoredEntry] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            Log.logger.warning(
                "Reading call log failed, starting fresh: \(String(describing: error), privacy: .public)")
            return []
        }
        do {
            return try JSONDecoder().decode([StoredEntry].self, from: data)
        } catch {
            Log.logger.warning(
                "Ignoring corrupt call log file, starting fresh: \(String(describing: error), privacy: .public)")
            return []
        }
    }

    private func coordinateRead<T>(at url: URL, _ body: (URL) throws -> T) throws -> T {
        var coordinatorError: NSError?
        var result: Result<T, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatorError) { coordinatedURL in
            result = Result { try body(coordinatedURL) }
        }
        if let coordinatorError { throw coordinatorError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    private func coordinateWrite(at url: URL, _ body: (URL) throws -> Void) throws {
        var coordinatorError: NSError?
        var innerError: (any Error)?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinatorError) {
            coordinatedURL in
            do {
                try body(coordinatedURL)
            } catch {
                innerError = error
            }
        }
        if let coordinatorError { throw coordinatorError }
        if let innerError { throw innerError }
    }
}
