public enum ConnectionTestResult: Equatable, Sendable {
    case connected(ServerStatus)
    case unimplemented
    case unauthenticated
    case unreachable(String)
    case other(String)
}
