public protocol SettingsStoring: Sendable {
    // Nil until the user has saved an endpoint.
    func load() async throws -> ServerSettings?
    func save(_ settings: ServerSettings) async throws
}
