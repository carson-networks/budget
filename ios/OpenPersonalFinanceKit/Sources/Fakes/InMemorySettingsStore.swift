import Domain

package actor InMemorySettingsStore: SettingsStoring {
    private var saved: ServerSettings?
    private var loadError: (any Error)?
    private var saveError: (any Error)?

    package init(
        settings: ServerSettings? = nil,
        loadError: (any Error)? = nil,
        saveError: (any Error)? = nil
    ) {
        saved = settings
        self.loadError = loadError
        self.saveError = saveError
    }

    package func load() throws -> ServerSettings? {
        if let loadError { throw loadError }
        return saved
    }

    package func save(_ settings: ServerSettings) throws {
        if let saveError { throw saveError }
        saved = settings
    }
}
