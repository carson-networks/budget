import Domain

public actor InMemorySettingsStore: SettingsStoring {
    private var saved: ServerSettings?
    private var loadError: (any Error)?
    private var saveError: (any Error)?

    public init(
        settings: ServerSettings? = nil,
        loadError: (any Error)? = nil,
        saveError: (any Error)? = nil
    ) {
        saved = settings
        self.loadError = loadError
        self.saveError = saveError
    }

    public func load() throws -> ServerSettings? {
        if let loadError { throw loadError }
        return saved
    }

    public func save(_ settings: ServerSettings) throws {
        if let saveError { throw saveError }
        saved = settings
    }
}
