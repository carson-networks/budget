public enum AccountLinkingError: Error, Equatable, Sendable {
    case notConfigured
    case unauthenticated
    case unimplemented
    case failedPrecondition(String)
    case unreachable(String)
    case other(String)
}
