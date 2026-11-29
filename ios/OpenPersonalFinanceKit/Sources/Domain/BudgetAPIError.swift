public enum BudgetAPIError: Error, Equatable, Sendable {
    case unauthenticated
    case unimplemented
    case failedPrecondition(String)
    case unreachable(String)
    case other(String)
}
