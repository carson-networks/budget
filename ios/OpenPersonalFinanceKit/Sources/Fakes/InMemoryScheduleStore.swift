import Domain

public actor InMemoryScheduleStore: ScheduleStoring {
    private var saved: SyncFrequency?
    private var injectedError: (any Error)?

    public init(frequency: SyncFrequency? = nil) {
        saved = frequency
    }

    public func frequency() throws -> SyncFrequency? {
        if let injectedError { throw injectedError }
        return saved
    }

    public func save(_ frequency: SyncFrequency) throws {
        if let injectedError { throw injectedError }
        saved = frequency
    }

    package func setInjectedError(_ error: (any Error)?) {
        injectedError = error
    }
}
