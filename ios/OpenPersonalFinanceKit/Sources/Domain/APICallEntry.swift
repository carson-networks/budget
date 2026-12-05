import Foundation

public struct APICallEntry: Identifiable, Equatable, Sendable {
    public enum Outcome: String, Equatable, Sendable {
        case success
        case unimplemented
        case unauthenticated
        case unreachable
        case failed
    }

    public let id: UUID
    public let date: Date
    public let method: String
    public let durationMs: Int
    public let outcome: Outcome
    // Counts and status codes only; never API keys, amounts, or merchant names.
    public let summary: String

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        method: String,
        durationMs: Int,
        outcome: Outcome,
        summary: String
    ) {
        self.id = id
        self.date = date
        self.method = method
        self.durationMs = durationMs
        self.outcome = outcome
        self.summary = summary
    }
}
