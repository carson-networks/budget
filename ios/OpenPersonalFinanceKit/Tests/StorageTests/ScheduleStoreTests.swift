import Domain
import Foundation
import Storage
import Testing

struct ScheduleStoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let store: ScheduleStore

    init() {
        store = ScheduleStore(directory: AppGroupDirectory(url: directory))
    }

    private var file: URL { directory.appending(path: "schedule.json") }

    @Test func hasNoChoiceUntilOneIsSaved() async throws {
        #expect(try await store.frequency() == nil)
    }

    @Test(arguments: SyncFrequency.allCases)
    func savesAndSurvivesANewInstance(frequency: SyncFrequency) async throws {
        try await store.save(frequency)
        let reopened = ScheduleStore(directory: AppGroupDirectory(url: directory))
        #expect(try await reopened.frequency() == frequency)
    }

    @Test func ignoresMalformedFrequencyAndAllowsOverwrite() async throws {
        try await store.save(.hourly)
        try Data(#"{"frequency":"monthly","updatedAt":0}"#.utf8).write(to: file)

        #expect(try await store.frequency() == nil)

        try await store.save(.daily)
        #expect(try await store.frequency() == .daily)
    }

    @Test func recoversFromCorruptFile() async throws {
        try await store.save(.hourly)
        try Data("not json".utf8).write(to: file)

        #expect(try await store.frequency() == nil)

        try await store.save(.weekly)
        #expect(try await store.frequency() == .weekly)
    }
}
