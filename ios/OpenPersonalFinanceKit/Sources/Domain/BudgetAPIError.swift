public enum BudgetAPIError: Error, Equatable, Sendable {
    case unauthenticated
    case notFound
    case failedPrecondition
    case unimplemented
    case unreachable(String)
    case other(String)
}
