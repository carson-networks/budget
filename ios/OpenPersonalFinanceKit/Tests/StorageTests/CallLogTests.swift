import Domain
import Foundation
import Storage
import Testing

struct CallLogTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let log: CallLog

    init() {
        log = CallLog(directory: AppGroupDirectory(url: directory))
    }

    private var file: URL { directory.appending(path: "call-log.json") }

    @Test func isEmptyInitially() async throws {
        #expect(try await log.entries().isEmpty)
    }

    @Test func appendsAndPersistsEntriesOldestFirst() async throws {
        let first = APICallEntry(
            date: Date(timeIntervalSince1970: 100),
            method: "GetStatus",
            durationMs: 12,
            outcome: .success,
            summary: "v0.30.0"
        )
        let second = APICallEntry(
            date: Date(timeIntervalSince1970: 200),
            method: "GetStatus",
            durationMs: 45,
            outcome: .unauthenticated,
            summary: "unauthenticated"
        )
        try await log.append(first)
        try await log.append(second)

        let reopened = CallLog(directory: AppGroupDirectory(url: directory))
        #expect(try await reopened.entries() == [first, second])
    }

    @Test func capsAtNewest200Entries() async throws {
        for index in 0..<205 {
            try await log.append(
                APICallEntry(
                    date: Date(timeIntervalSince1970: Double(index)),
                    method: "GetStatus",
                    durationMs: index,
                    outcome: .success,
                    summary: "call \(index)"
                )
            )
        }

        let entries = try await log.entries()
        #expect(entries.count == CallLog.capacity)
        #expect(entries.first?.summary == "call 5")
        #expect(entries.last?.summary == "call 204")
    }

    @Test func recoversFromCorruptFileAndSkipsMalformedEntries() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        #expect(try await log.entries().isEmpty)

        let validID = UUID()
        let mixedJSON = """
            [
              {"id":"not-a-uuid","timestamp":1,"method":"GetStatus","durationMs":5,"outcome":"success","summary":"bad"},
              {"id":"\(validID.uuidString)","timestamp":2,"method":"GetStatus","durationMs":10,"outcome":"bogus","summary":"bad2"},
              {"id":"\(validID.uuidString)","timestamp":3,"method":"GetStatus","durationMs":15,"outcome":"unreachable","summary":"offline"}
            ]
            """
        try Data(mixedJSON.utf8).write(to: file)

        let entries = try await log.entries()
        #expect(entries.count == 1)
        #expect(entries.first?.id == validID)
        #expect(entries.first?.outcome == .unreachable)
        #expect(entries.first?.summary == "offline")
    }
}
