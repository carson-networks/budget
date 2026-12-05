public protocol CallLogStoring: Sendable {
    func append(_ entry: APICallEntry) async throws
    // Oldest first.
    func entries() async throws -> [APICallEntry]
}
