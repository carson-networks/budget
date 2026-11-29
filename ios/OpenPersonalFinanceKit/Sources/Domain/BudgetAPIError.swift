public enum BudgetAPIError: Error, Equatable, Sendable {
    case unauthenticated
    case unimplemented
    case unreachable(String)
    case other(String)
}
