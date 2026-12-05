import Domain

public actor InMemoryCallLogStore: CallLogStoring {
    private var stored: [APICallEntry]

    public init(entries: [APICallEntry] = []) {
        self.stored = entries
    }

    public func append(_ entry: APICallEntry) {
        stored.append(entry)
    }

    public func entries() -> [APICallEntry] {
        stored
    }
}
